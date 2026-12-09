import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/services/plugin_runtime.dart';

/// Pins the one thing a per-side test cannot see: the code the **host** injects
/// must be the code the **shim** understands.
///
/// A Dart unit test only asserts on the string the host built, and a Node test
/// only asserts on the payload shape it was handed by hand. When the host encoded
/// settle payloads twice (`jsonEncode(jsonEncode(map))`) the sandbox received a
/// *string*, so `payload.status` came back undefined and every plugin Response
/// was flattened to `{ok: false, status: 0, body: ''}` — while both suites stayed
/// green. Here the real `PluginRuntime` produces the real injection, and the real
/// shim then evaluates it inside Node.
class _RecordingContext extends FlutterJsPlatformEmpty {
  /// Every `__todoSettle*` / `__todoSettleAll` the host injected, in order.
  final List<String> injections = <String>[];

  /// Intent tail handed to the driver, emitted exactly once.
  String intentJson = '[]';
  bool _emitted = false;
  bool _settled = false;

  @override
  JsEvalResult evaluate(String code, {String? sourceUrl}) {
    if (RegExp(r'var __TODO_PLUGIN_ID__ = "(.*?)";').hasMatch(code)) {
      return JsEvalResult('', null);
    }
    if (code.contains('JSON.stringify(__TODO_ASYNC_STATE__)')) {
      return JsEvalResult(
        _settled
            ? '{"done":true,"value":null,"error":null}'
            : '{"done":false,"value":null,"error":null}',
        null,
      );
    }
    if (code.contains('__TODO_INTENTS__.slice(')) {
      final tail = _emitted ? '[]' : intentJson;
      _emitted = true;
      return JsEvalResult(tail, null);
    }
    if (code.contains('JSON.stringify(__TODO_INTENTS__)')) {
      return JsEvalResult('[]', null);
    }
    if (code.startsWith('__todoSettle')) {
      injections.add(code);
      _settled = true;
      return JsEvalResult('', null);
    }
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

/// Runs [script] with the shipped bridge and shim, exactly as the app does.
String _runNode(String script) {
  final bridge = File(kBridgeAsset).readAsStringSync();
  final shim = File(kNodeShimAsset).readAsStringSync();
  final result = Process.runSync(
    'node',
    <String>['-e', '$bridge\n$shim\n$script'],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (result.exitCode != 0) {
    fail('node exited ${result.exitCode}: ${result.stderr}\nscript: $script');
  }
  return (result.stdout as String).trim();
}

/// Registers a pending request under [requestId] the way `fetch()` would, plays
/// the host's own injection and prints what the Promise settled with.
String _playSettlement(String requestId, String injection) => '''
  var resolveFn, rejectFn;
  var gate = new Promise(function (resolve, reject) { resolveFn = resolve; rejectFn = reject; });
  __TODO_ASYNC_PENDING__[$requestId] = {
    resolve: function (value) { resolveFn(value); },
    reject: function (error) { rejectFn(error); }
  };
  $injection;
  gate.then(function (r) {
    console.log(JSON.stringify({ ok: r.ok, status: r.status, body: r.body }));
  }, function (e) {
    console.log(JSON.stringify({ error: e && e.message ? e.message : String(e) }));
  });
''';

void main() {
  test('a fetch settlement the host builds is readable by the real shim',
      () async {
    final context = _RecordingContext()
      ..intentJson = jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{
          'op': 'netFetch',
          'args': <String, dynamic>{
            'requestId': 'net_1',
            'url': 'https://api.example.com/me',
          },
        },
      ]);
    final runtime = PluginRuntime(
      assetLoader: (String _) async => '',
      runtimeFactory: () => context,
      networkEnabled: () => true,
      handlerTimeout: const Duration(seconds: 2),
      pumpInterval: const Duration(milliseconds: 2),
      fetcher: (Map<String, dynamic> spec) async => HttpFetchResult(
        ok: true,
        status: 200,
        body: '{"name":"Ada"}',
      ),
    );

    await runtime.invoke(_plugin('alpha'), 'render');
    runtime.dispose();

    final injection = context.injections.single;
    expect(
      injection,
      startsWith('__todoSettle("net_1", true, {'),
      reason: 'the payload must be a JS object literal, not an escaped string',
    );

    final out = _runNode(_playSettlement('"net_1"', injection));
    final value = jsonDecode(out) as Map<String, dynamic>;
    expect(value['ok'], isTrue);
    expect(value['status'], 200);
    expect(value['body'], '{"name":"Ada"}');
  });

  test('a host-call settlement resolves the raw payload the plugin asked for',
      () async {
    final context = _RecordingContext()
      ..intentJson = jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{
          'op': 'hostCall',
          'args': <String, dynamic>{
            'requestId': 'net_1',
            'method': 'fs.pick',
            'args': <String, dynamic>{},
          },
        },
      ]);
    final runtime = PluginRuntime(
      assetLoader: (String _) async => '',
      runtimeFactory: () => context,
      networkEnabled: () => true,
      handlerTimeout: const Duration(seconds: 2),
      pumpInterval: const Duration(milliseconds: 2),
      hostCallHandler: (String method, Map<String, dynamic> args, String id) async =>
          <String, dynamic>{'ok': true, 'handleId': 'h7', 'size': 42},
    );

    await runtime.invoke(_plugin('alpha'), 'render');
    runtime.dispose();

    final injection = context.injections.single;
    expect(injection, startsWith('__todoSettleValue("net_1", true, {'),
        reason: 'the payload must be a JS object literal, not an escaped string');
    expect(injection, contains('"handleId":"h7"'), reason: 'fields, not a string');
    expect(injection, isNot(contains(r'\"')),
        reason: 'an escaped payload means the shim will read undefined fields');
  });

  test('the gateway-disabled reason survives into the rejected Promise',
      () async {
    final context = _RecordingContext()
      ..intentJson = jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{
          'op': 'netFetch',
          'args': <String, dynamic>{
            'requestId': 'net_1',
            'url': 'https://api.example.com/me',
          },
        },
      ]);
    final runtime = PluginRuntime(
      assetLoader: (String _) async => '',
      runtimeFactory: () => context,
      networkEnabled: () => false,
      handlerTimeout: const Duration(seconds: 2),
      pumpInterval: const Duration(milliseconds: 2),
      fetcher: (Map<String, dynamic> spec) async =>
          Completer<HttpFetchResult>().future,
    );

    final result = await runtime.invoke(_plugin('alpha'), 'render');
    runtime.dispose();

    expect(result.error, 'gateway disabled');
    expect(
      context.injections.single,
      startsWith('__todoSettleAll(false, {'),
      reason: 'the reason must travel as an object with an error field',
    );
    final out = _runNode(_playSettlement('"net_1"', context.injections.single));
    expect(
      (jsonDecode(out) as Map<String, dynamic>)['error'],
      contains('gateway disabled'),
      reason: 'a plugin catching the rejection must see why it failed',
    );
  });
}
