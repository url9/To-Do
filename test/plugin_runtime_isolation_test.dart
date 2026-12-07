import 'dart:convert';

import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/services/plugin_runtime.dart';

/// Regression: PluginRuntime owns ONE shared JavascriptRuntime. Every handler
/// is evaluated into the same global context, so two overlapping invokes used
/// to clobber each other's `__TODO_ASYNC_STATE__` — both callers then received
/// the LAST plugin's result. That is the "two plugins both show the later
/// installed one's content" bug: e.g. two home cards rendered in one frame.
///
/// This fake runtime deliberately behaves like the real one: the async state
/// it reports is whatever the most recent evaluate() installed, so without
/// serialization the first invoke reads the second plugin's value.
class _LastWriteWinsRuntime extends FlutterJsPlatformEmpty {
  Map<String, dynamic> _state = <String, dynamic>{};

  @override
  JsEvalResult evaluate(String code, {String? sourceUrl}) {
    final idMatch = RegExp(r'var __TODO_PLUGIN_ID__ = "(.*?)";').firstMatch(code);
    if (idMatch != null) {
      // A new invoke re-evaluates bridge + shim + source: model the shared
      // global state being replaced by this plugin's pending result.
      _state = <String, dynamic>{
        'done': true,
        'value': <String, dynamic>{'pluginId': idMatch.group(1)},
        'error': null,
      };
      return JsEvalResult('', null);
    }
    if (code.contains('JSON.stringify(__TODO_ASYNC_STATE__)')) {
      return JsEvalResult(jsonEncode(_state), null);
    }
    if (code.contains('JSON.stringify(__TODO_INTENTS__)')) {
      return JsEvalResult('[]', null);
    }
    return JsEvalResult('', null);
  }

  @override
  int executePendingJob() => 0;

  @override
  void dispose() {}
}

void main() {
  PluginRecord plugin(String id) => PluginRecord(
        manifest: PluginManifest(
          id: id,
          name: LocalizedText(en: id, zh: id),
          version: '1.0.0',
          description: const LocalizedText(en: '', zh: ''),
          main: 'index.js',
        ),
        source: 'installed',
        files: <String, String>{'index.js': 'module.exports = { render: function(){} };'},
      );

  test('concurrent invokes keep each plugin its own result', () async {
    final runtime = PluginRuntime(
      runtimeFactory: () => _LastWriteWinsRuntime(),
      assetLoader: (String _) async => '',
      pumpInterval: const Duration(milliseconds: 1),
    );

    final results = await Future.wait(<Future<PluginInvokeResult>>[
      runtime.invoke(plugin('alpha'), 'render'),
      runtime.invoke(plugin('beta'), 'render'),
    ]);

    expect(results[0].data?['pluginId'], 'alpha');
    expect(results[1].data?['pluginId'], 'beta');
  });

  test('invokes are serialized even when a later one is queued first', () async {
    final runtime = PluginRuntime(
      runtimeFactory: () => _LastWriteWinsRuntime(),
      assetLoader: (String _) async => '',
    );

    // Fire several overlapped invokes; each must still see its own id.
    final futures = <Future<PluginInvokeResult>>[
      for (final id in <String>['a', 'b', 'c', 'd'])
        runtime.invoke(plugin(id), 'describe'),
    ];
    final results = await Future.wait(futures);
    for (var i = 0; i < results.length; i++) {
      expect(results[i].data?['pluginId'], <String>['a', 'b', 'c', 'd'][i]);
    }
  });
}
