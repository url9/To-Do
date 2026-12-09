import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/services/plugin_engine.dart';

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
/// immediately, so this only guards against a missed wake. Each tick costs a
/// round-trip into the plugin's engine isolate, so a tight loop here would burn
/// host CPU for nothing instead of letting the request completion arrive.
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

/// Executes plugin JavaScript in QuickJS and exposes the host API through
/// `require('todo')`.
///
/// Every plugin gets its OWN QuickJS runtime (`JSRuntime` + `JSContext` per
/// plugin id). `xhr: false` is THE security boundary: no native fetch/XHR
/// polyfill can be loaded into any sandbox. Plugins stay declarative for writes
/// (intents applied by the host after the handler completes), but since API 2.4
/// handlers MAY be `async`: a `fetch()` Promise is registered in JS, the host
/// drives it through the single [HttpGateway], and the result is injected back
/// with `__todoSettle` while the microtask queue is pumped. A failing plugin
/// cannot call Dart directly or crash the host.
///
/// Per-plugin contexts mean handlers of *different* plugins no longer queue
/// behind one another: while plugin A waits for its request, plugin B runs on
/// its own context. Handlers of the SAME plugin stay serialized, because a run
/// owns the globals `__TODO_SNAPSHOT__`, `__TODO_INTENTS__` and
/// `__TODO_ASYNC_STATE__` of its context.
///
/// Since API 3.7 each context also runs on its OWN host isolate
/// ([IsolatePluginEngine]), so isolation is preemptive rather than cooperative:
/// plugin JavaScript no longer executes on the UI isolate, and a handler stuck
/// in a *synchronous* loop is killed once it passes [kEngineCpuBudget] instead
/// of blocking the app until [_handlerTimeout] abandons its sandbox. A kill
/// request against an isolate that is inside a native QuickJS call is only
/// delivered once that call returns, so a truly endless handler costs one leaked
/// thread until the process exits — the app and every other plugin keep running,
/// and the offending plugin gets a fresh isolate on its next handler call.
class PluginRuntime {
  PluginRuntime({
    Map<String, dynamic> Function()? snapshotProvider,
    Future<bool> Function(String op, Map<String, dynamic> args)? intentApplier,
    Future<String> Function(String asset)? assetLoader,
    JavascriptRuntime Function()? runtimeFactory,
    PluginEngine Function(String pluginId)? engineFactory,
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
        _engineFactory = engineFactory,
        _fetcher = fetcher,
        _streamer = streamer,
        _hostCallHandler = hostCallHandler,
        _networkEnabled = networkEnabled,
        _handlerTimeout = handlerTimeout ?? kHandlerTimeout,
        _pumpInterval = pumpInterval ?? kPumpInterval;

  final Map<String, dynamic> Function()? _snapshotProvider;
  final Future<bool> Function(String op, Map<String, dynamic> args)? _intentApplier;
  final Future<String> Function(String asset)? _assetLoader;

  /// Test-only escape hatch. A non-null factory pins the sandbox to an
  /// [InProcessPluginEngine] on the calling isolate, because the point of
  /// injecting a runtime is to inspect that very object from this isolate;
  /// production passes nothing and gets one isolate per plugin.
  final JavascriptRuntime Function()? _runtimeFactory;

  /// Test-only seam: hands the runtime a prepared engine for [pluginId], so a
  /// test can drive the death-and-rebuild bookkeeping of a killed isolate
  /// without a native QuickJS library, or run the real one on a short budget.
  /// Production passes nothing.
  final PluginEngine Function(String pluginId)? _engineFactory;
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

  /// Builds the engine backing one plugin sandbox.
  PluginEngine _newEngine(String pluginId) {
    final injected = _engineFactory?.call(pluginId);
    if (injected != null) return injected;
    final factory = _runtimeFactory;
    if (factory != null) return InProcessPluginEngine(factory());
    return IsolatePluginEngine();
  }

  /// One QuickJS context per plugin id, ordered least-recently-used first: an
  /// access removes and re-inserts the entry, so the front of the map is always
  /// the coldest sandbox. Bounded because every context owns a native heap *and*
  /// a host isolate.
  final Map<String, _PluginSandbox> _sandboxes = <String, _PluginSandbox>{};

  /// Maximum number of live QuickJS heaps. A plugin whose context was evicted
  /// simply gets a fresh one on its next handler run — no sandbox state survives
  /// a run, so eviction is invisible to plugins.
  static const int kMaxLiveSandboxes = 8;

  /// Returns [pluginId]'s sandbox, creating its engine on first use.
  ///
  /// A sandbox whose engine was killed for burning CPU is never handed out
  /// again: the plugin gets a brand-new isolate, i.e. a clean JS heap, so one
  /// runaway handler cannot poison the runs that follow it.
  _PluginSandbox _sandboxFor(String pluginId) {
    var sandbox = _sandboxes.remove(pluginId);
    if (sandbox != null && sandbox.dead) {
      sandbox.dispose();
      sandbox = null;
    }
    final created = sandbox == null;
    final entry = sandbox ?? _PluginSandbox(_newEngine(pluginId));
    _sandboxes[pluginId] = entry;
    if (created) _evictIdleSandboxes();
    return entry;
  }

  /// Frees the coldest idle engines until the live count fits
  /// [kMaxLiveSandboxes]. A sandbox whose handler is still running is never
  /// touched, and the one just returned is at the most-recently-used end.
  void _evictIdleSandboxes() {
    for (final entry in _sandboxes.entries.toList()) {
      if (_sandboxes.length <= kMaxLiveSandboxes) return;
      if (entry.value.pending > 0) continue;
      entry.value.dispose();
      _sandboxes.remove(entry.key);
    }
  }

  /// Drops a plugin's context, e.g. after it is uninstalled or disabled.
  ///
  /// A run that is still in flight keeps its context until it finishes — freeing
  /// an engine the driver is evaluating into is undefined behaviour — and the
  /// run itself frees it on the way out.
  void forget(String pluginId) {
    final sandbox = _sandboxes.remove(pluginId);
    if (sandbox == null) return;
    if (sandbox.pending > 0) {
      sandbox.retiring = true;
      return;
    }
    sandbox.dispose();
  }

  Future<String> _source(PluginRecord record) async {
    final main = record.manifest.main;
    final source = record.files[main] ?? record.files['index.js'];
    if (source != null) return source;
    throw const FormatException('Plugin entry file not found');
  }

  /// Calls [handler] on a plugin, drives any async work to completion, applies
  /// host intents, and returns the handler result with intent outcomes.
  ///
  /// Runs are serialized per plugin: two handlers of the same plugin share one
  /// context, so the second waits for the first to release it. Handlers of
  /// different plugins do not wait for each other.
  Future<PluginInvokeResult> invoke(
    PluginRecord record,
    String handler, [
    Map<String, dynamic> payload = const <String, dynamic>{},
  ]) {
    final _PluginSandbox sandbox;
    try {
      sandbox = _sandboxFor(record.manifest.id);
    } catch (_) {
      // No QuickJS engine: fail closed like a handler that throws, rather than
      // surfacing an error the caller has to special-case.
      return Future<PluginInvokeResult>.value(const PluginInvokeResult());
    }
    final previous = sandbox.tail;
    final release = Completer<void>();
    sandbox.tail = release.future;
    sandbox.pending += 1;
    return previous
        .then((_) => _invoke(sandbox, record, handler, payload))
        .whenComplete(() {
      sandbox.pending -= 1;
      // A killed engine is never reusable, so it goes even though the plugin is
      // still installed; forget() may also have raced this run and asked to be
      // cleaned up at the end.
      final dead = sandbox.dead;
      if (dead || (sandbox.retiring && sandbox.pending == 0)) {
        // Only untrack our own entry — a reinstall may already have installed a
        // fresh sandbox under the same id.
        if (identical(_sandboxes[record.manifest.id], sandbox)) {
          _sandboxes.remove(record.manifest.id);
        }
        sandbox.dispose();
      }
      if (!release.isCompleted) release.complete();
    });
  }

  /// Actual handler execution. Only called through [invoke]'s per-plugin queue
  /// so one context is never used by two of its own handlers at once.
  Future<PluginInvokeResult> _invoke(
    _PluginSandbox sandbox,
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
      await sandbox.evaluate(code);

      // Drive async work: pump microtasks, dispatch netFetch intents through
      // the host's single gateway, settle the JS Promises, repeat until the
      // handler settles or the safety timeout fires.
      String? error;
      try {
        error = await _driveAsync(sandbox, pluginId);
      } finally {
        // The run owns its stream subscriptions and wake waiters; nothing may
        // outlive it, even when the driver throws. Pending injections are
        // flushed first so the final state read sees the rejection the driver
        // just asked for.
        await sandbox.flushInjections();
        sandbox.endRun();
      }

      // Collect the final handler state and all intents produced.
      final state = await sandbox.readState();
      final rawIntents = await sandbox.readAllIntents();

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
    } on PluginEngineDeadException catch (e) {
      // The handler was stopped from outside, not by a bug in its own code: say
      // so, because a silently empty result would look like a plugin that
      // returned nothing. invoke() drops this sandbox so the next run of the
      // plugin gets a fresh isolate.
      return PluginInvokeResult(error: e.message);
    } catch (_) {
      return const PluginInvokeResult();
    }
  }

  /// Pumps the QuickJS microtask queue and services network requests until the
  /// handler settles. Returns an error string on timeout/disable, else null.
  Future<String?> _driveAsync(_PluginSandbox sandbox, String pluginId) async {
    final deadline = DateTime.now().add(_handlerTimeout);
    final dispatched = <String>{};
    var pendingPicks = 0;
    sandbox.resetForRun();
    final generation = sandbox.generation;

    while (true) {
      await sandbox.pump();

      final state = await sandbox.readState();
      if (state['done'] == true) return null;

      // Network module off => abort everything, sandbox goes fully local.
      final enabled = _networkEnabled?.call() ?? true;
      if (!enabled) {
        sandbox.settleAll(generation, false, 'gateway disabled');
        return 'gateway disabled';
      }

      // A file picker blocks on the user, not the network. Pause the deadline
      // while a pick is outstanding so a slow chooser is not a "timeout".
      if (pendingPicks == 0 && DateTime.now().isAfter(deadline)) {
        sandbox.settleAll(generation, false, 'handler timeout');
        return 'handler timeout';
      }

      // Dispatch new network calls and host RPCs. These are consumed here; none
      // is applied by AppState.
      final wakes = sandbox.wakeCount;
      for (final item in await sandbox.readIntentTail()) {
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
          _dispatchFetch(sandbox, generation, spec, requestId);
        } else if (op == 'netStream') {
          _dispatchStream(sandbox, generation, spec, requestId);
        } else {
          final method = spec['method'] as String? ?? '';
          if (method == 'fs.pick') pendingPicks++;
          _dispatchHostCall(sandbox, generation, spec, requestId, pluginId, () {
            if (method == 'fs.pick' && pendingPicks > 0) pendingPicks--;
          });
        }
      }

      await sandbox.awaitWake(wakes, _pumpInterval);
    }
  }

  /// Runs one generic host RPC (fs.*, remote.request, job.start) and settles
  /// the JS Promise with the returned map. A missing handler fails closed.
  void _dispatchHostCall(
    _PluginSandbox sandbox,
    int generation,
    Map<String, dynamic> spec,
    String requestId,
    String pluginId,
    void Function() onSettled,
  ) {
    final handler = _hostCallHandler;
    if (handler == null) {
      sandbox.settleValue(
          generation, requestId, false, <String, dynamic>{'error': 'host call unavailable'});
      onSettled();
      return;
    }
    final method = spec['method'] as String? ?? '';
    final args = spec['args'] is Map
        ? Map<String, dynamic>.from(spec['args'] as Map)
        : <String, dynamic>{};
    handler(method, args, pluginId).then(
      (value) {
        sandbox.settleValue(generation, requestId, true, value);
        onSettled();
      },
      onError: (Object e) {
        sandbox.settleValue(
            generation, requestId, false, <String, dynamic>{'error': '$e'});
        onSettled();
      },
    );
  }

  /// Sends one gateway request (fire-and-forget) and injects its outcome back
  /// into JS as a Promise settlement. A missing fetcher rejects immediately so
  /// an unconfigured runtime never hangs.
  void _dispatchFetch(
    _PluginSandbox sandbox,
    int generation,
    Map<String, dynamic> spec,
    String requestId,
  ) {
    final fetcher = _fetcher;
    if (fetcher == null) {
      sandbox.settleFetch(generation, requestId,
          HttpFetchResult.error('network gateway unavailable'));
      return;
    }
    fetcher(spec).then(
      (result) => sandbox.settleFetch(generation, requestId, result),
      onError: (Object e) =>
          sandbox.settleFetch(generation, requestId, HttpFetchResult.error('$e')),
    );
  }

  /// Subscribes to a gateway chunk stream and pushes every decoded chunk into
  /// the JS async iterator buffer, closing it on done/error. Each injection
  /// pumps the microtask queue so `for await` advances.
  ///
  /// The subscription belongs to this handler run: once the driver leaves, no
  /// JS promise is listening any more, so it is cancelled rather than left to
  /// deliver chunks into a context that has moved on.
  void _dispatchStream(
    _PluginSandbox sandbox,
    int generation,
    Map<String, dynamic> spec,
    String requestId,
  ) {
    final streamer = _streamer;
    if (streamer == null) {
      sandbox.pushChunk(generation, requestId, null, true, 'streaming gateway unavailable');
      return;
    }
    try {
      final subscription = streamer(spec).listen(
        (chunk) => sandbox.pushChunk(generation, requestId, chunk as String?, false, null),
        onError: (Object e) =>
            sandbox.pushChunk(generation, requestId, null, true, '$e'),
        onDone: () => sandbox.pushChunk(generation, requestId, null, true, null),
      );
      sandbox.streams.add(subscription);
    } catch (e) {
      sandbox.pushChunk(generation, requestId, null, true, '$e');
    }
  }

  /// Loads a plugin module and returns its static `contributes` block.
  Future<Map<String, dynamic>?> contributions(PluginRecord record) async {
    final result = await invoke(record, 'describe');
    return result.data?['contributes'] is Map
        ? Map<String, dynamic>.from(result.data!['contributes'] as Map)
        : null;
  }

  void dispose() {
    for (final sandbox in _sandboxes.values.toList()) {
      sandbox.dispose();
    }
    _sandboxes.clear();
  }
}

/// One plugin's QuickJS context plus everything the async driver tracks for it.
///
/// The driver state used to live on [PluginRuntime] because there was a single
/// shared context: one intent cursor, one wake counter, one serialization lock.
/// That made every plugin wait behind every other one, so a handler that never
/// settled stalled the whole app. Each sandbox now owns its own copy, which is
/// what lets two plugins wait for their network results independently.
///
/// The context itself is reached only through [PluginEngine], so every JS step is
/// a future: in production that future is answered by this plugin's own host
/// isolate and can be preempted when a handler will not return.
class _PluginSandbox {
  _PluginSandbox(this.engine);

  final PluginEngine engine;

  /// Handler runs of THIS plugin, one at a time. Two runs of one plugin share a
  /// context, so the globals `__TODO_SNAPSHOT__`, `__TODO_INTENTS__` and
  /// `__TODO_ASYNC_STATE__` would otherwise collide mid-flight.
  Future<void> tail = Future<void>.value();

  /// Handler runs queued or executing on this context. A sandbox is never
  /// freed while it is greater than zero, and the last run out disposes it if
  /// [retiring] was set meanwhile.
  int pending = 0;

  /// Set by [PluginRuntime.forget] when the plugin is dropped mid-run; the run
  /// frees the context as it finishes instead of having it pulled away.
  bool retiring = false;

  /// True once the native runtime has been freed. Blocks every later injection.
  bool disposed = false;

  /// True once the engine reported it is gone — killed for overrunning its CPU
  /// budget, or stopped. The owning [PluginRuntime] must not hand this sandbox
  /// to another run.
  bool dead = false;

  /// Index of the first intent the driver has not read yet. `__TODO_INTENTS__`
  /// only ever grows, so the driver reads a tail slice instead of re-serializing
  /// every intent (bodies included) on every tick.
  int intentCursor = 0;

  /// Injections queued behind one another, in the order the host produced them.
  /// The engine answers one step at a time, but several host results can be
  /// in flight at once (two responses landing together, a chunk stream plus a
  /// host call); chaining them here keeps `__todoSettle` before `__todoSettleAll`
  /// instead of letting an isolate round-trip reorder the story the shim reads.
  Future<void> _injections = Future<void>.value();

  /// Incremented whenever the host injects a result into this context. The
  /// driver waits on it instead of polling on a fixed timer: each tick costs a
  /// round-trip to the plugin isolate, so a fast poll would burn host CPU while
  /// the request completion is already on its way.
  int wakeCount = 0;
  final List<Completer<void>> wakeWaiters = <Completer<void>>[];

  /// Gateway stream subscriptions opened by the current run.
  final List<StreamSubscription<String>> streams = <StreamSubscription<String>>[];

  /// Bumped when a handler run starts and again when it ends. Host injections
  /// carry the run they were dispatched under and drop themselves once it is not
  /// the current one, so a response that lands after its handler settled or
  /// timed out can neither wake a driver that is gone nor leak into the *next*
  /// run of this plugin.
  int generation = 0;

  /// Rewinds the intent cursor for a new run: the injected bundle rebuilds
  /// `__TODO_INTENTS__` from scratch, so the driver starts reading at zero again.
  void resetForRun() {
    intentCursor = 0;
  }

  /// Releases everything the run held: subscriptions are cancelled, waiters are
  /// completed rather than abandoned, and the run is closed so no further
  /// injection can reach it.
  void endRun() {
    generation += 1;
    for (final subscription in streams) {
      unawaited(subscription.cancel());
    }
    streams.clear();
    final waiters = List<Completer<void>>.of(wakeWaiters);
    wakeWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  /// Wakes the driver after an injection landed.
  void _signalWake() {
    wakeCount += 1;
    if (wakeWaiters.isEmpty) return;
    final waiters = List<Completer<void>>.of(wakeWaiters);
    wakeWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  /// Resolves as soon as a host result lands, with [pumpInterval] as a safety
  /// net so a missed wake can never hang the handler.
  Future<void> awaitWake(int since, Duration pumpInterval) {
    if (wakeCount != since) return Future<void>.value();
    final waiter = Completer<void>();
    wakeWaiters.add(waiter);
    return waiter.future.timeout(pumpInterval, onTimeout: () {});
  }

  /// Runs one engine step and records a death report, so the owner drops this
  /// sandbox instead of handing a dead isolate to the next run.
  Future<String> _step(Future<String?> Function() request) async {
    try {
      return await request() ?? '';
    } on PluginEngineDeadException {
      dead = true;
      rethrow;
    }
  }

  /// Evaluates [code] on this plugin's context.
  Future<String> evaluate(String code) => _step(() => engine.evaluate(code));

  /// Runs the QuickJS microtask queue once.
  Future<void> pump() async {
    await _step(() async {
      await engine.pump();
      return null;
    });
  }

  /// The handler's settled state, exactly as the bridge wrote it.
  Future<Map<String, dynamic>> readState() async {
    final decoded = jsonDecode(await evaluate('JSON.stringify(__TODO_ASYNC_STATE__)'));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  /// Every intent this run produced, for [PluginRuntime] to apply.
  Future<dynamic> readAllIntents() async =>
      jsonDecode(await evaluate('JSON.stringify(__TODO_INTENTS__)'));

  /// Reads only the intents produced since the previous tick.
  Future<List<dynamic>> readIntentTail() async {
    final decoded = jsonDecode(
        await evaluate('JSON.stringify(__TODO_INTENTS__.slice($intentCursor))'));
    if (decoded is! List) return const <dynamic>[];
    intentCursor += decoded.length;
    return decoded;
  }

  /// True while injections for run [run] still have somewhere to go.
  bool _accepts(int run) => !disposed && run == generation;

  /// Evaluates [code] and pumps the microtask queue so the handler advances,
  /// then wakes whoever is waiting on this context.
  ///
  /// Fire-and-forget by design: host results arrive from gateway callbacks, not
  /// from the driver loop. They are chained, so they still reach the context in
  /// the order the host produced them.
  void _inject(String code) {
    _injections = _injections
        .then((_) => _runInjection(code), onError: (Object _) {});
  }

  Future<void> _runInjection(String code) async {
    try {
      await evaluate(code);
      await pump();
      _signalWake();
    } catch (_) {
      // Either the engine is gone — the driver sees that on its next step — or
      // the injected script failed, which is what the synchronous injection
      // already ignored.
    }
  }

  /// Completes once every queued injection has reached the engine. The driver
  /// awaits this before reading the final state, so a rejection it just asked
  /// for is visible to the caller.
  Future<void> flushInjections() => _injections;

  /// Injection contract for host results: the payload is a **single-encoded**
  /// JSON value, so the expression the sandbox evaluates is a plain JS object
  /// literal (`{"ok":true,"status":200,...}`). That is how `__TODO_HTTP_RESULTS__`
  /// is injected too, and how the shim reads it (`payload.status`, `payload.error`).
  /// Double-encoding here would hand the shim a string and silently flatten every
  /// Response to `{ok:false, status:0, body:''}`. `__TODO_SNAPSHOT__` is the one
  /// deliberately double-encoded value, paired with `JSON.parse` in the bridge.
  void settleAll(int run, bool ok, String reason) {
    if (!_accepts(run)) return;
    final payload = jsonEncode(<String, String>{'error': reason});
    _inject('__todoSettleAll($ok, $payload)');
  }

  void settleFetch(int run, String requestId, HttpFetchResult result) {
    if (!_accepts(run)) return;
    final payload = jsonEncode(result.toJson());
    _inject('__todoSettle(${jsonEncode(requestId)}, ${result.ok}, $payload)');
  }

  void settleValue(int run, String requestId, bool ok, Map<String, dynamic> payload) {
    if (!_accepts(run)) return;
    final payloadLit = jsonEncode(payload);
    _inject('__todoSettleValue(${jsonEncode(requestId)}, $ok, $payloadLit)');
  }

  void pushChunk(
      int run, String requestId, String? chunk, bool done, String? error) {
    if (!_accepts(run)) return;
    final id = jsonEncode(requestId);
    final chunkLit = chunk == null ? 'null' : jsonEncode(chunk);
    final errorLit = error == null ? 'null' : jsonEncode(error);
    _inject('__todoPushChunk($id, $chunkLit, $done, $errorLit)');
  }

  /// Frees the engine. In production that stops the isolate owning this
  /// QuickJS `JSContext` and `JSRuntime` — the teardown flutter_js' shared
  /// runtime never did — and drops the plugin's whole host thread.
  void dispose() {
    if (disposed) return;
    disposed = true;
    endRun();
    unawaited(engine.dispose().catchError((Object _) {}));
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
