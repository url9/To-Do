import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_js/flutter_js.dart';
import 'package:todo/models/plugin.dart';

/// Executes plugin JavaScript inside an embedded QuickJS runtime.
///
/// The shim exposes a Node-like `module` / `require` surface. Plugins stay
/// declarative: handlers receive and return JSON, so no bidirectional
/// Dart↔JS callback bridge is required.
class PluginRuntime {
  JavascriptRuntime? _jsRuntime;

  JavascriptRuntime get _runtime => _jsRuntime ??= getJavascriptRuntime();

  Future<String> _source(PluginRecord record) async {
    final main = record.manifest.main;
    final source = record.files[main] ?? record.files['index.js'];
    if (source != null) return source;
    throw const FormatException('Plugin entry file not found');
  }

  /// Calls [handler] on a plugin and returns its JSON result, or null when the
  /// plugin does not implement it or the script fails.
  Future<Map<String, dynamic>?> invoke(
    PluginRecord record,
    String handler, [
    Map<String, dynamic> payload = const <String, dynamic>{},
  ]) async {
    try {
      final shim = await rootBundle.loadString('assets/js/node-shim.js');
      final source = await _source(record);
      final payloadLiteral = jsonEncode(jsonEncode(payload));
      final code = '''
$shim
$source
var __todoPayload = $payloadLiteral;
var __todoHandler = (typeof module !== 'undefined' && module.exports &&
  typeof module.exports['$handler'] === 'function')
  ? module.exports['$handler'] : null;
JSON.stringify({
  ok: true,
  data: __todoHandler ? __todoHandler(JSON.parse(__todoPayload)) : null
});
''';
      final result = _runtime.evaluate(code);
      final raw = result.stringResult;
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final data = decoded['data'];
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } catch (_) {
      return null;
    }
  }

  /// Loads a plugin module and returns its static `contributes` block.
  Future<Map<String, dynamic>?> contributions(PluginRecord record) async {
    final result = await invoke(record, 'describe');
    return result?['contributes'] is Map
        ? Map<String, dynamic>.from(result!['contributes'] as Map)
        : null;
  }

  void dispose() {
    _jsRuntime?.evaluate('close();');
    _jsRuntime = null;
  }
}
