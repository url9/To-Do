import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:todo/models/plugin.dart';

/// Bridge bundle assets. Kept here so the runtime and the contract tests share
/// one definition of where the host API lives (assets/bridge/, next to
/// assets/plugins/). protocol.json is the single source of truth for the API
/// version and method list; todo-bridge.js is validated against it by tests.
const String kBridgeDir = 'assets/bridge';
const String kBridgeAsset = '$kBridgeDir/todo-bridge.js';
const String kNodeShimAsset = '$kBridgeDir/node-shim.js';
const String kProtocolAsset = '$kBridgeDir/protocol.json';

/// Maximum wall-clock time a single async plugin handler may run. Prevents a
/// handler that awaits a never-settling Promise from hanging the host.
const Duration kHandlerTimeout = Duration(seconds: 30);

/// How long the driver waits between microtask pumps while waiting on network.
const Duration kPumpInterval = Duration(milliseconds: 10);

/// Result of invoking a plugin handler.
///
/// [data] is the handler's JSON return value. [applied] reports how many host
/// intents were executed, and [results] holds each intent's outcome in order.
class PluginInvokeResult {
  const PluginInvokeResult({
    this.data,
    this.applied = 0,
    this.results = const <bool>[],
    this.error,
  });

  final Map<String, dynamic>? data;
  final int applied;
  final List<bool> results;

  /// Non-null when the handler threw or timed out. Normal plugins should not
  /// surface this; it exists so a misbehaving plugin fails loudly.
  final String? error;
}

/// Executes plugin JavaScript inside an embedded QuickJS runtime and exposes
/// the host API through `require('todo')`.
///
/// The runtime is created with `xhr: false`, so flutter_js's native fetch/XHR
/// polyfills never load — there is no network bypass. Plugins stay declarative
/// for writes (intents applied by the host after the handler completes), but
/// since API 2.4 handlers MAY be `async`: a `fetch()` Promise is registered in
/// JS, the host drives it through the single [HttpGateway], and the result is
/// injected back with `__todoSettle` while the microtask queue is pumped. A
/// failing plugin cannot call Dart directly or crash the host.
class PluginRuntime {
  PluginRuntime({
    Map<String, dynamic> Function()? snapshotProvider,
    Future<bool> Function(String op, Map<String, dynamic> args)? intentApplier,
    Future<String> Function(String asset)? assetLoader,
    JavascriptRuntime Function()? runtimeFactory,
    Future<HttpFetchResult> Function(Map<String, dynamic> spec)? fetcher,
    Stream<String> Function(Map<String, dynamic> spec)? streamer,
    bool Function()? networkEnabled,
    Duration? handlerTimeout,
    Duration? pumpInterval,
  })  : _snapshotProvider = snapshotProvider,
        _intentApplier = intentApplier,
        _assetLoader = assetLoader,
        _runtimeFactory = runtimeFactory,
        _fetcher = fetcher,
        _streamer = streamer,
        _networkEnabled = networkEnabled,
        _handlerTimeout = handlerTimeout ?? kHandlerTimeout,
        _pumpInterval = pumpInterval ?? kPumpInterval;

  final Map<String, dynamic> Function()? _snapshotProvider;
  final Future<bool> Function(String op, Map<String, dynamic> args)? _intentApplier;
  final Future<String> Function(String asset)? _assetLoader;
  final JavascriptRuntime Function()? _runtimeFactory;
  final Future<HttpFetchResult> Function(Map<String, dynamic> spec)? _fetcher;
  final Stream<String> Function(Map<String, dynamic> spec)? _streamer;
  final bool Function()? _networkEnabled;
  final Duration _handlerTimeout;
  final Duration _pumpInterval;

  Future<String> _loadAsset(String path) =>
      _assetLoader?.call(path) ?? rootBundle.loadString(path);

  JavascriptRuntime? _jsRuntime;

  /// Single shared runtime for all plugins. `xhr: false` is THE security
  /// boundary: no native fetch/XHR polyfill can be loaded into the sandbox.
  JavascriptRuntime get _runtime => _jsRuntime ??= (_runtimeFactory?.call() ??
      getJavascriptRuntime(xhr: false));

  /// Serializes handler execution on the single shared runtime.
  ///
  /// Every invoke() evaluates the bridge, shim and plugin source into the ONE
  /// global JS context and then waits for async work via [_driveAsync]. Without
  /// a lock, two overlapping invokes (e.g. two home cards or a card plus a
  /// describe() refresh) interleave: plugin B's evaluate overwrites the shared
  /// `__TODO_ASYNC_STATE__` / `__TODO_INTENTS__` / `__TODO_PLUGIN_ID__` that
  /// plugin A is still reading, so both callers end up with the LAST plugin's
  /// result. Running one handler at a time keeps that global state coherent.
  Future<void> _invokeTail = Future<void>.value();

  Future<String> _source(PluginRecord record) async {
    final main = record.manifest.main;
    final source = record.files[main] ?? record.files['index.js'];
    if (source != null) return source;
    throw const FormatException('Plugin entry file not found');
  }

  /// Calls [handler] on a plugin, drives any async work to completion, applies
  /// host intents, and returns the handler result with intent outcomes.
  ///
  /// Invocations are serialized: the shared JS runtime must finish one handler
  /// before the next starts, otherwise their global sandbox state collides.
  Future<PluginInvokeResult> invoke(
    PluginRecord record,
    String handler, [
    Map<String, dynamic> payload = const <String, dynamic>{},
  ]) {
    final previous = _invokeTail;
    final completer = Completer<void>();
    _invokeTail = completer.future;
    return previous.then((_) => _invoke(record, handler, payload)).whenComplete(() {
      if (!completer.isCompleted) completer.complete();
    });
  }

  /// Actual handler execution. Only called through [invoke]'s serialization
  /// queue so the single shared runtime is never used by two handlers at once.
  Future<PluginInvokeResult> _invoke(
    PluginRecord record,
    String handler, [
    Map<String, dynamic> payload = const <String, dynamic>{},
  ]) async {
    try {
      final shim = await _loadAsset(kNodeShimAsset);
      final bridge = await _loadAsset(kBridgeAsset);
      final source = await _source(record);

      final pluginId = record.manifest.id;
      final snapshot = _snapshotProvider?.call() ?? const <String, dynamic>{};

      // Storage is per-plugin: strip the full store out of the shared snapshot
      // and inject ONLY this plugin's document. A plugin can never observe
      // another plugin's stored data through the bridge.
      final allStorage = snapshot['pluginStorage'];
      final storageDoc = allStorage is Map && allStorage[pluginId] is Map
          ? Map<String, dynamic>.from(allStorage[pluginId] as Map)
          : <String, dynamic>{};
      // Storage management info is caller-scoped: every plugin may read the
      // global limits and its own quota/usage, but only the Storage Module can
      // see the full overview of all plugins. Strip the raw subtree so nothing
      // leaks through snapshot() and inject a per-caller view instead.
      final rawStorage = snapshot['storage'];
      final storageInfo = <String, dynamic>{};
      if (rawStorage is Map) {
        for (final key in <String>[
          'totalLimitBytes', 'minQuotaBytes', 'defaultQuotaBytes',
          'totalUsageBytes', 'totalQuotaBytes',
        ]) {
          if (rawStorage.containsKey(key)) storageInfo[key] = rawStorage[key];
        }
        final overview = rawStorage['overview'];
        if (overview is List) {
          if (pluginId == 'builtin.storage') {
            storageInfo['overview'] = overview;
          } else {
            final own = overview
                .whereType<Map>()
                .where((row) => row['id'] == pluginId)
                .toList();
            storageInfo['overview'] = own;
          }
        }
      }
      // Cache document is isolated exactly like storage: strip the full map
      // (already excluded from the shared snapshot here) and inject only the
      // caller's own cache doc as __TODO_STORAGE_CACHE__.
      final allCache = snapshot['pluginCache'];
      final cacheDoc = allCache is Map && allCache[pluginId] is Map
          ? Map<String, dynamic>.from(allCache[pluginId] as Map)
          : <String, dynamic>{};
      final sandboxSnapshot = Map<String, dynamic>.from(snapshot)
        ..remove('pluginStorage')
        ..remove('pluginCache')
        ..remove('storage');

      final snapshotLiteral = jsonEncode(jsonEncode(sandboxSnapshot));
      // Single-encoded on purpose: storage.get()/cacheGet() expect a plain
      // object literal (typeof === 'object'), unlike the double-encoded
      // snapshot that the bridge JSON.parse()s once.
      final storageLiteral = jsonEncode(storageDoc);
      final cacheLiteral = jsonEncode(cacheDoc);
      final storageInfoLiteral = jsonEncode(storageInfo);
      final pluginIdLiteral = jsonEncode(pluginId);
      final payloadLiteral = jsonEncode(jsonEncode(payload));

      final code = '''
var __TODO_SNAPSHOT__ = $snapshotLiteral;
var __TODO_PLUGIN_ID__ = $pluginIdLiteral;
var __TODO_STORAGE__ = $storageLiteral;
var __TODO_STORAGE_CACHE__ = $cacheLiteral;
var __TODO_STORAGE_INFO__ = $storageInfoLiteral;
var __TODO_INTENTS__ = [];
// Fresh async state each invoke: a failed handler must never inherit the
// previous plugin's result. The shim's guarded initializer sees this defined.
var __TODO_ASYNC_STATE__ = { done: false, value: null, error: null };
$bridge
$shim
$source
var __todoPayload = JSON.parse($payloadLiteral);
__todoRunHandler('$handler', __todoPayload);
''';
      _runtime.evaluate(code);

      // Drive async work: pump microtasks, dispatch netFetch intents through
      // the host's single gateway, settle the JS Promises, repeat until the
      // handler settles or the safety timeout fires.
      final error = await _driveAsync();

      // Collect the final handler state and all intents produced.
      final stateRaw = _runtime.evaluate('JSON.stringify(__TODO_ASYNC_STATE__)').stringResult;
      final state = jsonDecode(stateRaw) as Map<String, dynamic>;
      final intentsRaw = _runtime.evaluate('JSON.stringify(__TODO_INTENTS__)').stringResult;
      final rawIntents = jsonDecode(intentsRaw);

      final outcomes = <bool>[];
      if (rawIntents is List && _intentApplier != null) {
        for (final item in rawIntents) {
          if (item is! Map) {
            outcomes.add(false);
            continue;
          }
          // netFetch/netStream intents are consumed by the driver, never by
          // AppState. Cancellation intents are applied by AppState to abort the
          // real gateway requests.
          if (item['op'] == 'netFetch' || item['op'] == 'netStream') {
            outcomes.add(true);
            continue;
          }
          final op = item['op'];
          final args = item['args'];
          if (op is! String || op.isEmpty) {
            outcomes.add(false);
            continue;
          }
          try {
            final appliedArgs = args is Map
                ? Map<String, dynamic>.from(args)
                : <String, dynamic>{};
            // The caller identity is owned by the host, never by the plugin:
            // a forged/spoofed __pluginId in args is overwritten here so a
            // handler cannot write into another plugin's storage slot.
            appliedArgs['__pluginId'] = pluginId;
            final applied = await _intentApplier(op, appliedArgs);
            outcomes.add(applied);
          } catch (_) {
            outcomes.add(false);
          }
        }
      }

      final data = state['value'];
      final resultData = data is Map ? Map<String, dynamic>.from(data) : null;
      final handlerError = error ?? (state['error'] as String?);
      return PluginInvokeResult(
        data: resultData,
        applied: outcomes.length,
        results: outcomes,
        error: handlerError,
      );
    } catch (_) {
      return const PluginInvokeResult();
    }
  }

  /// Pumps the QuickJS microtask queue and services network requests until the
  /// handler settles. Returns an error string on timeout/disable, else null.
  Future<String?> _driveAsync() async {
    final deadline = DateTime.now().add(_handlerTimeout);
    final dispatched = <String>{};

    while (true) {
      _runtime.executePendingJob();

      final stateRaw = _runtime.evaluate('JSON.stringify(__TODO_ASYNC_STATE__)').stringResult;
      final state = jsonDecode(stateRaw) as Map<String, dynamic>;
      if (state['done'] == true) return null;

      // Network module off => abort everything, sandbox goes fully local.
      final enabled = _networkEnabled?.call() ?? true;
      if (!enabled) {
        _runtime.evaluate('__todoSettleAll(false, "gateway disabled")');
        _runtime.executePendingJob();
        return 'gateway disabled';
      }

      if (DateTime.now().isAfter(deadline)) {
        _runtime.evaluate('__todoSettleAll(false, "handler timeout")');
        _runtime.executePendingJob();
        return 'handler timeout';
      }

      // Drain the intent queue for netFetch/netStream requests and dispatch
      // new ones. Both are consumed here; neither is applied by AppState.
      final intentsRaw = _runtime.evaluate('JSON.stringify(__TODO_INTENTS__)').stringResult;
      final intents = jsonDecode(intentsRaw);
      if (intents is List) {
        for (final item in intents) {
          if (item is! Map) continue;
          final op = item['op'];
          if (op != 'netFetch' && op != 'netStream') continue;
          final args = item['args'];
          if (args is! Map) continue;
          final spec = Map<String, dynamic>.from(args);
          final requestId = spec['requestId'] as String?;
          if (requestId == null || dispatched.contains(requestId)) continue;
          dispatched.add(requestId);
          if (op == 'netFetch') {
            _dispatchFetch(spec, requestId);
          } else {
            _dispatchStream(spec, requestId);
          }
        }
      }

      await Future<void>.delayed(_pumpInterval);
    }
  }

  /// Sends one gateway request (fire-and-forget) and injects its outcome back
  /// into JS as a Promise settlement. A missing fetcher rejects immediately so
  /// an unconfigured runtime never hangs.
  void _dispatchFetch(Map<String, dynamic> spec, String requestId) {
    final fetcher = _fetcher;
    if (fetcher == null) {
      _settleLater(requestId, false, HttpFetchResult.error('network gateway unavailable'));
      return;
    }
    fetcher(spec).then(
      (result) => _settleLater(requestId, result.ok, result),
      onError: (Object e) => _settleLater(requestId, false, HttpFetchResult.error('$e')),
    );
  }

  /// Subscribes to a gateway chunk stream and pushes every decoded chunk into
  /// the JS async iterator buffer, closing it on done/error. Each injection
  /// pumps the microtask queue so `for await` advances.
  void _dispatchStream(Map<String, dynamic> spec, String requestId) {
    final streamer = _streamer;
    if (streamer == null) {
      _pushChunk(requestId, null, true, 'streaming gateway unavailable');
      return;
    }
    try {
      streamer(spec).listen(
        (chunk) => _pushChunk(requestId, chunk as String?, false, null),
        onError: (Object e) => _pushChunk(requestId, null, true, '$e'),
        onDone: () => _pushChunk(requestId, null, true, null),
      );
    } catch (e) {
      _pushChunk(requestId, null, true, '$e');
    }
  }

  void _pushChunk(String requestId, String? chunk, bool done, String? error) {
    final id = jsonEncode(requestId);
    final chunkLit = chunk == null ? 'null' : jsonEncode(chunk);
    final errorLit = error == null ? 'null' : jsonEncode(error);
    _runtime.evaluate('__todoPushChunk($id, $chunkLit, $done, $errorLit)');
    _runtime.executePendingJob();
  }

  void _settleLater(String requestId, bool ok, HttpFetchResult result) {
    final payload = jsonEncode(jsonEncode(result.toJson()));
    _runtime.evaluate('__todoSettle(${jsonEncode(requestId)}, $ok, $payload)');
    _runtime.executePendingJob();
  }

  /// Loads a plugin module and returns its static `contributes` block.
  Future<Map<String, dynamic>?> contributions(PluginRecord record) async {
    final result = await invoke(record, 'describe');
    return result.data?['contributes'] is Map
        ? Map<String, dynamic>.from(result.data!['contributes'] as Map)
        : null;
  }

  void dispose() {
    _jsRuntime?.evaluate('close();');
    _jsRuntime = null;
  }
}

/// Response-like payload handed back to a JS `fetch()` Promise. Mirrors the
/// subset of the Fetch API the shim exposes: ok/status/body/text()/json().
class HttpFetchResult {
  const HttpFetchResult({
    required this.ok,
    this.status,
    this.body,
    this.error,
  });

  final bool ok;
  final int? status;
  final String? body;
  final String? error;

  factory HttpFetchResult.error(String message) =>
      HttpFetchResult(ok: false, error: message);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'ok': ok,
        if (status != null) 'status': status,
        if (body != null) 'body': body,
        if (error != null) 'error': error,
      };
}
