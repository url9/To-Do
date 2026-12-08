import 'dart:async';
import 'dart:convert';

import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/services/plugin_runtime.dart';

/// A handler that awaits a response that never arrives.
///
/// The point of these tests is the host's two escape hatches: turning the
/// Network Module off, and the handler timeout. Both must actually reach the
/// plugin — as the invoke error *and* as the rejection reason the awaited
/// Promise sees — otherwise a stalled handler just sits there until the runtime
/// abandons its context.
class _StalledContext extends FlutterJsPlatformEmpty {
  int runs = 0;
  String? _pendingRequest;

  /// Every `__todoSettleAll(...)` the host injected, in order.
  final List<String> settlements = <String>[];

  @override
  JsEvalResult evaluate(String code, {String? sourceUrl}) {
    final idMatch = RegExp(r'var __TODO_PLUGIN_ID__ = "(.*?)";').firstMatch(code);
    if (idMatch != null) {
      runs += 1;
      _pendingRequest = 'req_$runs';
      return JsEvalResult('', null);
    }

    if (code.contains('JSON.stringify(__TODO_ASYNC_STATE__)')) {
      return JsEvalResult('{"done":false,"value":null,"error":null}', null);
    }

    final slice = RegExp(r'__TODO_INTENTS__\.slice\((\d+)\)').firstMatch(code);
    if (slice != null) {
      final from = int.parse(slice.group(1)!);
      final request = from == 0 ? _pendingRequest : null;
      _pendingRequest = null;
      final tail = request == null
          ? const <Map<String, dynamic>>[]
          : <Map<String, dynamic>>[
              <String, dynamic>{
                'op': 'netFetch',
                'args': <String, dynamic>{
                  'requestId': request,
                  'url': 'https://example.com/$request',
                },
              },
            ];
      return JsEvalResult(jsonEncode(tail), null);
    }

    if (code.contains('JSON.stringify(__TODO_INTENTS__)')) {
      return JsEvalResult('[]', null);
    }

    if (code.startsWith('__todoSettleAll(')) settlements.add(code);
    return JsEvalResult('', null);
  }

  @override
  int executePendingJob() => 0;
}

PluginRecord _plugin(String id) => PluginRecord(
      manifest: PluginManifest(
        id: id,
        name: LocalizedText(en: id, zh: id),
        version: '1.0.0',
        description: const LocalizedText(en: '', zh: ''),
        main: 'index.js',
      ),
      source: 'installed',
      files: <String, String>{
        'index.js': 'module.exports = { render: async function(){} };',
      },
    );

PluginRuntime _runtime({
  required _StalledContext context,
  required bool Function() networkEnabled,
  required Duration handlerTimeout,
}) =>
    PluginRuntime(
      assetLoader: (String _) async => '',
      runtimeFactory: () => context,
      networkEnabled: networkEnabled,
      handlerTimeout: handlerTimeout,
      pumpInterval: const Duration(milliseconds: 2),
      // Parked forever: the host must be the one to break the wait.
      fetcher: (Map<String, dynamic> _) => Completer<HttpFetchResult>().future,
    );

void main() {
  test('disabling the Network Module settles the handler with a reason',
      () async {
    final context = _StalledContext();
    final runtime = _runtime(
      context: context,
      networkEnabled: () => false,
      handlerTimeout: const Duration(seconds: 5),
    );

    final result = await runtime
        .invoke(_plugin('alpha'), 'render')
        .timeout(const Duration(seconds: 2));

    expect(result.error, 'gateway disabled');
    expect(
      context.settlements.single,
      allOf(contains('false'), contains('gateway disabled')),
      reason: 'the awaited Promise must reject, not hang',
    );
    runtime.dispose();
  });

  test('a handler that outlives its deadline is settled, not abandoned',
      () async {
    final context = _StalledContext();
    final runtime = _runtime(
      context: context,
      networkEnabled: () => true,
      handlerTimeout: const Duration(milliseconds: 40),
    );

    final result = await runtime
        .invoke(_plugin('alpha'), 'render')
        .timeout(const Duration(seconds: 5));

    expect(result.error, 'handler timeout');
    expect(context.settlements, isNotEmpty);
    expect(context.settlements.last, contains('handler timeout'));
    runtime.dispose();
  });
}
