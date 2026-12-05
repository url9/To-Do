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

/// Result of invoking a plugin handler.
///
/// [data] is the handler's JSON return value. [applied] reports how many host
/// intents were executed, and [results] holds each intent's outcome in order.
class PluginInvokeResult {
  const PluginInvokeResult({
    this.data,
    this.applied = 0,
    this.results = const <bool>[],
  });

  final Map<String, dynamic>? data;
  final int applied;
  final List<bool> results;
}

/// Executes plugin JavaScript inside an embedded QuickJS runtime and exposes
/// the host API through `require('todo')`.
///
/// Plugins stay declarative: handlers receive and return JSON. Reads are
/// served from an injected snapshot; writes are recorded as intents the host
/// validates and applies to AppState after the handler returns. A failing
/// plugin therefore cannot call Dart directly or crash the host.
class PluginRuntime {
  PluginRuntime({
    Map<String, dynamic> Function()? snapshotProvider,
    Future<bool> Function(String op, Map<String, dynamic> args)? intentApplier,
    Future<String> Function(String asset)? assetLoader,
  })  : _snapshotProvider = snapshotProvider,
        _intentApplier = intentApplier,
        _assetLoader = assetLoader;

  final Map<String, dynamic> Function()? _snapshotProvider;
  final Future<bool> Function(String op, Map<String, dynamic> args)? _intentApplier;
  final Future<String> Function(String asset)? _assetLoader;

  Future<String> _loadAsset(String path) =>
      _assetLoader?.call(path) ?? rootBundle.loadString(path);

  JavascriptRuntime? _jsRuntime;
  JavascriptRuntime get _runtime => _jsRuntime ??= getJavascriptRuntime();

  Future<String> _source(PluginRecord record) async {
    final main = record.manifest.main;
    final source = record.files[main] ?? record.files['index.js'];
    if (source != null) return source;
    throw const FormatException('Plugin entry file not found');
  }

  /// Calls [handler] on a plugin, applies any host intents it produced, and
  /// returns the handler result together with intent outcomes.
  Future<PluginInvokeResult> invoke(
    PluginRecord record,
    String handler, [
    Map<String, dynamic> payload = const <String, dynamic>{},
  ]) async {
    try {
      final shim = await _loadAsset(kNodeShimAsset);
      final bridge = await _loadAsset(kBridgeAsset);
      final source = await _source(record);

      final snapshot = _snapshotProvider?.call() ?? const <String, dynamic>{};
      final snapshotLiteral = jsonEncode(jsonEncode(snapshot));
      final payloadLiteral = jsonEncode(jsonEncode(payload));

      // Inject a fresh snapshot, reset the intent queue, then load the bridge
      // (which defines TodoBridge and captures the snapshot), shim and plugin.
      final code = '''
var __TODO_SNAPSHOT__ = $snapshotLiteral;
var __TODO_INTENTS__ = [];
$bridge
$shim
$source
var __todoPayload = $payloadLiteral;
var __todoHandler = (typeof module !== 'undefined' && module.exports &&
  typeof module.exports['$handler'] === 'function')
  ? module.exports['$handler'] : null;
var __todoData = __todoHandler ? __todoHandler(JSON.parse(__todoPayload)) : null;
// Async backstop: an `async` handler returns a thenable even if the global
// Promise was shadowed by the shim. Reject it loudly instead of silently
// serialising a Promise to {} and leaving the caller with no result.
if (__todoData != null && typeof __todoData.then === 'function') {
  throw new Error('Async plugin handlers are not supported (no event loop). Return a plain value.');
}
JSON.stringify({
  ok: true,
  data: __todoData != null ? __todoData : null,
  intents: __TODO_INTENTS__
});
''';
      final result = _runtime.evaluate(code);
      final raw = result.stringResult;
      if (raw.trim().isEmpty) return const PluginInvokeResult();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final data = decoded['data'];
      final resultData = data is Map ? Map<String, dynamic>.from(data) : null;

      final rawIntents = decoded['intents'];
      final outcomes = <bool>[];
      if (rawIntents is List && _intentApplier != null) {
        for (final item in rawIntents) {
          if (item is! Map) {
            outcomes.add(false);
            continue;
          }
          final op = item['op'];
          final args = item['args'];
          if (op is! String || op.isEmpty) {
            outcomes.add(false);
            continue;
          }
          try {
            final applied = await _intentApplier(
              op,
              args is Map ? Map<String, dynamic>.from(args) : <String, dynamic>{},
            );
            outcomes.add(applied);
          } catch (_) {
            // One bad intent must not stop the rest or crash the host.
            outcomes.add(false);
          }
        }
      }
      return PluginInvokeResult(
        data: resultData,
        applied: outcomes.length,
        results: outcomes,
      );
    } catch (_) {
      return const PluginInvokeResult();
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
    _jsRuntime?.evaluate('close();');
    _jsRuntime = null;
  }
}
