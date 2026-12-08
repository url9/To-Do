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

/// Safety-net period the async driver waits for a host result before re-checking
/// the sandbox. Not a poll rate: every result injection wakes the driver
/// immediately, so this only guards against a missed wake. A tight loop here
/// would keep the UI isolate busy inside synchronous QuickJS `evaluate` calls
/// and starve the very request completions the handler is waiting for.
const Duration kPumpInterval = Duration(milliseconds: 250);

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
    Future<Map<String, dynamic>> Function(
            String method, Map<String, dynamic> args, String pluginId)?
        hostCallHandler,
    bool Function()? networkEnabled,
    Duration? handlerTimeout,
    Duration? pumpInterval,
  })  : _snapshotProvider = snapshotProvider,
        _intentApplier = intentApplier,
        _assetLoader = assetLoader,
        _runtimeFactory = runtimeFactory,
        _fetcher = fetcher,
        _streamer = streamer,
        _hostCallHandler = hostCallHandler,
        _networkEnabled = networkEnabled,
        _handlerTimeout = handlerTimeout ?? kHandlerTimeout,
        _pumpInterval = pumpInterval ?? kPumpInterval;

  final Map<String, dynamic> Function()? _snapshotProvider;
  final Future<bool> Function(String op, Map<String, dynamic> args)? _intentApplier;
  final Future<String> Function(String asset)? _assetLoader;
  final JavascriptRuntime Function()? _runtimeFactory;
  final Future<HttpFetchResult> Function(Map<String, dynamic> spec)? _fetcher;
  final Stream<String> Function(Map<String, dynamic> spec)? _streamer;
  final Future<Map<String, dynamic>> Function(
          String method, Map<String, dynamic> args, String pluginId)?
      _hostCallHandler;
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
      // Jobs, file handles and secret *names* are per-plugin too. Stripping the
      // shared maps and injecting only the caller's slice keeps one plugin from
      // enumerating another's uploads, files or credential names.
      final allJobs = snapshot['jobs'];
      final ownJobs = allJobs is Map && allJobs[pluginId] is Map
          ? Map<String, dynamic>.from(allJobs[pluginId] as Map)
          : <String, dynamic>{};
      final allFiles = snapshot['files'];
      final ownFiles = allFiles is Map && allFiles[pluginId] is List
          ? List<dynamic>.from(allFiles[pluginId] as List)
          : <dynamic>[];
      final allSecretNames = snapshot['secretNames'];
      final ownSecretNames = allSecretNames is Map && allSecretNames[pluginId] is List
          ? List<dynamic>.from(allSecretNames[pluginId] as List)
          : <dynamic>[];
      // Completed HTTP responses and OAuth results are owner-scoped too. The
      // shared tables (and their per-owner indexes) are stripped from the
      // sandbox snapshot; only the caller's own bucket is injected, so a
      // response body or an authorization code can never cross plugins.
      final allHttp = snapshot['httpResultsByPlugin'];
      final ownHttpResults = allHttp is Map && allHttp[pluginId] is Map
          ? Map<String, dynamic>.from(allHttp[pluginId] as Map)
          : <String, dynamic>{};
      final allOauth = snapshot['oauthResultsByPlugin'];
      final ownOauthResults = allOauth is Map && allOauth[pluginId] is Map
          ? Map<String, dynamic>.from(allOauth[pluginId] as Map)
          : <String, dynamic>{};
      final sandboxSnapshot = Map<String, dynamic>.from(snapshot)
        ..remove('pluginStorage')
        ..remove('pluginCache')
        ..remove('storage')
        ..remove('jobs')
        ..remove('files')
        ..remove('secretNames')
        ..remove('httpResults')
        ..remove('httpResultsByPlugin')
        ..remove('oauthResults')
        ..remove('oauthResultsByPlugin');

      final snapshotLiteral = jsonEncode(jsonEncode(sandboxSnapshot));
      // Single-encoded on purpose: storage.get()/cacheGet() expect a plain
      // object literal (typeof === 'object'), unlike the double-encoded
      // snapshot that the bridge JSON.parse()s once.
      final storageLiteral = jsonEncode(storageDoc);
      final cacheLiteral = jsonEncode(cacheDoc);
      final storageInfoLiteral = jsonEncode(storageInfo);
      final jobsLiteral = jsonEncode(ownJobs);
      final filesLiteral = jsonEncode(ownFiles);
      final secretsLiteral = jsonEncode(ownSecretNames);
      final httpResultsLiteral = jsonEncode(ownHttpResults);
      final oauthResultsLiteral = jsonEncode(ownOauthResults);
      final pluginIdLiteral = jsonEncode(pluginId);
      final payloadLiteral = jsonEncode(jsonEncode(payload));

      final code = '''
var __TODO_SNAPSHOT__ = $snapshotLiteral;
var __TODO_PLUGIN_ID__ = $pluginIdLiteral;
var __TODO_STORAGE__ = $storageLiteral;
var __TODO_STORAGE_CACHE__ = $cacheLiteral;
var __TODO_STORAGE_INFO__ = $storageInfoLiteral;
var __TODO_JOBS__ = $jobsLiteral;
var __TODO_FILES__ = $filesLiteral;
var __TODO_SECRETS__ = $secretsLiteral;
var __TODO_HTTP_RESULTS__ = $httpResultsLiteral;
var __TODO_OAUTH_RESULTS__ = $oauthResultsLiteral;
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
      final error = await _driveAsync(pluginId);
      // Nobody is waiting on the driver any more; drop dangling wake waiters.
      _wakeWaiters.clear();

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
          if (item['op'] == 'netFetch' ||
              item['op'] == 'netStream' ||
              item['op'] == 'hostCall') {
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

  /// Index of the first intent the driver has not read yet. `__TODO_INTENTS__`
  /// only ever grows, so the driver reads a tail slice instead of re-serializing
  /// every intent (bodies included) on every tick.
  int _intentCursor = 0;

  /// Incremented whenever the host injects a result into JS. The driver waits
  /// on this instead of polling the sandbox on a fixed timer: `evaluate` is a
  /// synchronous FFI call, so a 100 Hz poll would keep the UI isolate busy and
  /// starve the very request completions it is waiting for.
  int _wakeCount = 0;
  final List<Completer<void>> _wakeWaiters = <Completer<void>>[];

  void _signalWake() {
    _wakeCount += 1;
    if (_wakeWaiters.isEmpty) return;
    final waiters = List<Completer<void>>.of(_wakeWaiters);
    _wakeWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  /// Resolves as soon as a host result lands, with [_pumpInterval] as a safety
  /// net so a missed wake can never hang the handler.
  Future<void> _awaitWake(int since) {
    if (_wakeCount != since) return Future<void>.value();
    final waiter = Completer<void>();
    _wakeWaiters.add(waiter);
    return waiter.future.timeout(_pumpInterval, onTimeout: () {});
  }

  /// Reads only the intents produced since the previous tick.
  List<dynamic> _readIntentTail() {
    final raw = _runtime
        .evaluate('JSON.stringify(__TODO_INTENTS__.slice($_intentCursor))')
        .stringResult;
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const <dynamic>[];
    _intentCursor += decoded.length;
    return decoded;
  }

  /// Pumps the QuickJS microtask queue and services network requests until the
  /// handler settles. Returns an error string on timeout/disable, else null.
  Future<String?> _driveAsync(String pluginId) async {
    final deadline = DateTime.now().add(_handlerTimeout);
    final dispatched = <String>{};
    var pendingPicks = 0;
    _intentCursor = 0;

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

      // A file picker blocks on the user, not the network. Pause the deadline
      // while a pick is outstanding so a slow chooser is not a "timeout".
      if (pendingPicks == 0 && DateTime.now().isAfter(deadline)) {
        _runtime.evaluate('__todoSettleAll(false, "handler timeout")');
        _runtime.executePendingJob();
        return 'handler timeout';
      }

      // Dispatch new network calls and host RPCs. These are consumed here; none
      // is applied by AppState.
      final wakes = _wakeCount;
      for (final item in _readIntentTail()) {
        if (item is! Map) continue;
        final op = item['op'];
        if (op != 'netFetch' && op != 'netStream' && op != 'hostCall') continue;
        final args = item['args'];
        if (args is! Map) continue;
        final spec = Map<String, dynamic>.from(args);
        final requestId = spec['requestId'] as String?;
        if (requestId == null || dispatched.contains(requestId)) continue;
        dispatched.add(requestId);
        // Caller identity is host-owned: overwrite anything a plugin put in
        // the spec so it can only reach its own files.
        spec['__pluginId'] = pluginId;
        if (op == 'netFetch') {
          _dispatchFetch(spec, requestId);
        } else if (op == 'netStream') {
          _dispatchStream(spec, requestId);
        } else {
          final method = spec['method'] as String? ?? '';
          if (method == 'fs.pick') pendingPicks++;
          _dispatchHostCall(spec, requestId, pluginId, () {
            if (method == 'fs.pick' && pendingPicks > 0) pendingPicks--;
          });
        }
      }

      await _awaitWake(wakes);
    }
  }

  /// Runs one generic host RPC (fs.*, remote.request, job.start) and settles
  /// the JS Promise with the returned map. A missing handler fails closed.
  void _dispatchHostCall(
    Map<String, dynamic> spec,
    String requestId,
    String pluginId,
    void Function() onSettled,
  ) {
    final handler = _hostCallHandler;
    if (handler == null) {
      _settleHostLater(requestId, false, <String, dynamic>{'error': 'host call unavailable'});
      onSettled();
      return;
    }
    final method = spec['method'] as String? ?? '';
    final args = spec['args'] is Map
        ? Map<String, dynamic>.from(spec['args'] as Map)
        : <String, dynamic>{};
    handler(method, args, pluginId).then(
      (value) {
        _settleHostLater(requestId, true, value);
        onSettled();
      },
      onError: (Object e) {
        _settleHostLater(requestId, false, <String, dynamic>{'error': '$e'});
        onSettled();
      },
    );
  }

  void _settleHostLater(String requestId, bool ok, Map<String, dynamic> payload) {
    final payloadLit = jsonEncode(jsonEncode(payload));
    _runtime.evaluate('__todoSettleValue(${jsonEncode(requestId)}, $ok, $payloadLit)');
    _runtime.executePendingJob();
    _signalWake();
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
    _signalWake();
  }

  void _settleLater(String requestId, bool ok, HttpFetchResult result) {
    final payload = jsonEncode(jsonEncode(result.toJson()));
    _runtime.evaluate('__todoSettle(${jsonEncode(requestId)}, $ok, $payload)');
    _runtime.executePendingJob();
    _signalWake();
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
    this.statusText,
    this.body,
    this.bodyBase64,
    this.headers,
    this.error,
    this.encoding,
    this.fileId,
    this.size,
    this.truncated = false,
  });

  final bool ok;
  final int? status;
  final String? statusText;
  final String? body;
  final String? bodyBase64;
  final Map<String, String>? headers;
  final String? error;
  final String? encoding;
  final String? fileId;
  final int? size;
  final bool truncated;

  factory HttpFetchResult.error(String message) =>
      HttpFetchResult(ok: false, error: message);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'ok': ok,
        if (status != null) 'status': status,
        if (statusText != null) 'statusText': statusText,
        if (body != null) 'body': body,
        if (bodyBase64 != null) 'bodyBase64': bodyBase64,
        if (headers != null && headers!.isNotEmpty) 'headers': headers,
        if (error != null) 'error': error,
        if (encoding != null) 'encoding': encoding,
        if (fileId != null) 'fileId': fileId,
        if (size != null) 'size': size,
        if (truncated) 'truncated': true,
      };
}
