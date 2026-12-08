import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/http_service.dart';
import 'package:todo/services/oauth_service.dart';
import 'package:todo/services/plugin_runtime.dart';
import 'package:todo/services/storage_service.dart';

/// Regression: completed HTTP responses and OAuth results used to live in ONE
/// shared snapshot table (`httpResults` / `oauthResults`). Any plugin with the
/// Network Module on could therefore read another plugin's response bodies
/// (ima note contents, search results, ...) and consume its authorization
/// code with a single `net.results()` / `auth.results()` call.
///
/// Every result is now namespaced by the host-stamped caller id and injected
/// per plugin; consume/cancel are scoped the same way.
class _FakeTransport implements HttpTransport {
  final List<HttpRequest> sent = <HttpRequest>[];
  final Map<String, Completer<HttpResponse>> _pending =
      <String, Completer<HttpResponse>>{};
  final List<String> cancelled = <String>[];

  @override
  Future<HttpResponse> send(HttpRequest request) {
    sent.add(request);
    final completer = Completer<HttpResponse>();
    _pending[request.requestId] = completer;
    return completer.future;
  }

  void resolve(String key, {int status = 200, String body = 'ok'}) =>
      _pending.remove(key)?.complete(HttpResponse(status: status, body: body));

  @override
  void cancel(String key) {
    cancelled.add(key);
    _pending.remove(key)?.completeError('cancelled');
  }

  @override
  void cancelAll() {
    for (final key in List<String>.from(_pending.keys)) {
      cancel(key);
    }
  }

  @override
  Stream<String> stream(HttpRequest request) async* {
    final response = await send(request);
    yield response.body;
  }
}

class _FakeOAuthPlatform implements OAuthPlatform {
  final List<String> launched = <String>[];
  final StreamController<String> _callbacks = StreamController<String>.broadcast();

  @override
  Future<bool> launchUrl(String url) async {
    launched.add(url);
    return true;
  }

  @override
  Stream<String> get callbacks => _callbacks.stream;

  void emit(String uri) => _callbacks.add(uri);

  void dispose() => _callbacks.close();
}

/// Captures the code PluginRuntime evaluates so a test can assert exactly what
/// the sandbox was given.
class _CapturingRuntime extends FlutterJsPlatformEmpty {
  final List<String> evaluated = <String>[];

  @override
  JsEvalResult evaluate(String code, {String? sourceUrl}) {
    evaluated.add(code);
    if (code.contains('JSON.stringify(__TODO_ASYNC_STATE__)')) {
      return JsEvalResult('{"done":true,"value":null,"error":null}', null);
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
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  AppState makeState(HttpGateway gateway, {OAuthFlow? oauthFlow}) => AppState(
        storage: StorageService(key: 'result_isolation_test'),
        httpGateway: gateway,
        oauthFlow: oauthFlow,
      );

  Future<void> enableNetwork(AppState state) async {
    await state.load();
    if (!state.networkModuleEnabled) {
      await state.togglePlugin(AppState.networkModuleId);
    }
  }

  group('HTTP results are isolated per plugin', () {
    test('each plugin only sees its own bucket, even with the same request id',
        () async {
      final transport = _FakeTransport();
      final state = makeState(HttpGateway(transport: transport));
      await enableNetwork(state);

      await state.applyIntent('httpRequest', <String, dynamic>{
        '__pluginId': 'plugin.ima',
        'requestId': 'r1',
        'url': 'https://api.example.com/note',
      });
      await state.applyIntent('httpRequest', <String, dynamic>{
        '__pluginId': 'plugin.other',
        'requestId': 'r1',
        'url': 'https://api.example.com/other',
      });
      // Both requests must be dispatched: same id, different namespaces.
      expect(transport.sent, hasLength(2));

      transport.resolve(
        HttpGateway.scopedKey('plugin.ima', 'r1'),
        body: 'IMA-NOTE-BODY',
      );
      transport.resolve(
        HttpGateway.scopedKey('plugin.other', 'r1'),
        body: 'OTHER-BODY',
      );
      await Future<void>.delayed(Duration.zero);

      final byPlugin =
          state.pluginSnapshot()['httpResultsByPlugin'] as Map<String, dynamic>;
      expect(byPlugin.keys, containsAll(<String>['plugin.ima', 'plugin.other']));
      expect(
        ((byPlugin['plugin.ima'] as Map)['r1'] as Map)['body'],
        'IMA-NOTE-BODY',
      );
      expect(
        ((byPlugin['plugin.other'] as Map)['r1'] as Map)['body'],
        'OTHER-BODY',
      );
    });

    test('a plugin cannot consume another plugin result', () async {
      final transport = _FakeTransport();
      final state = makeState(HttpGateway(transport: transport));
      await enableNetwork(state);

      await state.applyIntent('httpRequest', <String, dynamic>{
        '__pluginId': 'plugin.ima',
        'requestId': 'r2',
        'url': 'https://api.example.com/note',
      });
      transport.resolve(HttpGateway.scopedKey('plugin.ima', 'r2'), body: 'SECRET');
      await Future<void>.delayed(Duration.zero);

      final foreign = await state.applyIntent('consumeHttp', <String, dynamic>{
        '__pluginId': 'plugin.other',
        'requestId': 'r2',
      });
      expect(foreign, isFalse, reason: 'must not consume a foreign result');

      final owner = await state.applyIntent('consumeHttp', <String, dynamic>{
        '__pluginId': 'plugin.ima',
        'requestId': 'r2',
      });
      expect(owner, isTrue);
    });

    test('netCancel / netCancelAll never touch another plugin traffic', () async {
      final transport = _FakeTransport();
      final state = makeState(HttpGateway(transport: transport));
      await enableNetwork(state);

      await state.applyIntent('httpRequest', <String, dynamic>{
        '__pluginId': 'plugin.ima',
        'requestId': 'a',
        'url': 'https://api.example.com/a',
      });
      await state.applyIntent('httpRequest', <String, dynamic>{
        '__pluginId': 'plugin.other',
        'requestId': 'b',
        'url': 'https://api.example.com/b',
      });

      // Cancelling a foreign id is a no-op.
      await state.applyIntent('netCancel', <String, dynamic>{
        '__pluginId': 'plugin.other',
        'requestId': 'a',
      });
      expect(transport.cancelled, isEmpty);

      // cancelAll is scoped to the caller.
      await state.applyIntent('netCancelAll', <String, dynamic>{
        '__pluginId': 'plugin.other',
      });
      expect(transport.cancelled, <String>[HttpGateway.scopedKey('plugin.other', 'b')]);
    });

    test('the sandbox never receives the shared result tables', () async {
      final runtime = _CapturingRuntime();
      final pluginRuntime = PluginRuntime(
        snapshotProvider: () => <String, dynamic>{
          'httpResults': <String, dynamic>{
            'r1': <String, dynamic>{'requestId': 'r1', 'body': 'IMA-NOTE-BODY'},
          },
          'httpResultsByPlugin': <String, dynamic>{
            'plugin.ima': <String, dynamic>{
              'r1': <String, dynamic>{'requestId': 'r1', 'body': 'IMA-NOTE-BODY'},
            },
            'plugin.other': <String, dynamic>{
              'r2': <String, dynamic>{'requestId': 'r2', 'body': 'OTHER-BODY'},
            },
          },
          'oauthResults': <String, dynamic>{},
          'oauthResultsByPlugin': <String, dynamic>{},
        },
        assetLoader: (String _) async => '',
        runtimeFactory: () => runtime,
        pumpInterval: const Duration(milliseconds: 1),
      );

      final record = PluginRecord(
        manifest: PluginManifest(
          id: 'plugin.other',
          name: const LocalizedText(en: 'Other', zh: 'Other'),
          version: '1.0.0',
          description: const LocalizedText(en: '', zh: ''),
          main: 'index.js',
        ),
        source: 'installed',
        files: <String, String>{'index.js': 'module.exports = {};'},
      );
      await pluginRuntime.invoke(record, 'render');

      final code = runtime.evaluated.firstWhere((c) => c.contains('__TODO_PLUGIN_ID__'));
      expect(code, isNot(contains('IMA-NOTE-BODY')),
          reason: 'another plugin response body must never reach the sandbox');
      expect(code, isNot(contains('"httpResults"')),
          reason: 'the shared result table must be stripped from the snapshot');
      expect(code, isNot(contains('"httpResultsByPlugin"')),
          reason: 'the owner index must be stripped from the snapshot');
      expect(
        code,
        contains('var __TODO_HTTP_RESULTS__ = {"r2":{"requestId":"r2","body":"OTHER-BODY"}}'),
        reason: 'only the caller bucket is injected',
      );
    });
  });

  group('OAuth results are isolated per plugin', () {
    test('codes are only readable and consumable by the owning plugin', () async {
      final platform = _FakeOAuthPlatform();
      final flow = OAuthFlow(platform: platform);
      final state = makeState(HttpGateway(transport: _FakeTransport()), oauthFlow: flow);
      await state.load();

      await state.applyIntent('startOAuth', <String, dynamic>{
        '__pluginId': 'plugin.ima',
        'clientId': 'client',
        'authUrl': 'https://login.example.com/authorize',
        'redirectScheme': 'todobridge',
        'state': 'req-1',
      });
      platform.emit('todobridge://oauth?code=CODE-IMA&state=req-1');
      await pumpEventQueue();

      final byPlugin =
          state.pluginSnapshot()['oauthResultsByPlugin'] as Map<String, dynamic>;
      expect(byPlugin.keys, <String>['plugin.ima']);
      expect(((byPlugin['plugin.ima'] as Map)['req-1'] as Map)['code'], 'CODE-IMA');

      // Another plugin cannot consume it.
      expect(
        await state.applyIntent('consumeOAuth', <String, dynamic>{
          '__pluginId': 'plugin.other',
          'requestId': 'req-1',
        }),
        isFalse,
      );
      expect(
        await state.applyIntent('consumeOAuth', <String, dynamic>{
          '__pluginId': 'plugin.ima',
          'requestId': 'req-1',
        }),
        isTrue,
      );

      state.dispose();
      flow.dispose();
      platform.dispose();
    });

    test('a plugin cannot start a flow on behalf of another plugin', () async {
      final platform = _FakeOAuthPlatform();
      final flow = OAuthFlow(platform: platform);
      final state = makeState(HttpGateway(transport: _FakeTransport()), oauthFlow: flow);
      await state.load();

      await state.applyIntent('startOAuth', <String, dynamic>{
        '__pluginId': 'plugin.ima',
        // A forged owner id must be ignored in favour of the stamped one.
        'pluginId': 'plugin.other',
        'clientId': 'client',
        'authUrl': 'https://login.example.com/authorize',
        'redirectScheme': 'todobridge',
        'state': 'req-2',
      });
      platform.emit('todobridge://oauth?code=CODE&state=req-2');
      await pumpEventQueue();

      final byPlugin =
          state.pluginSnapshot()['oauthResultsByPlugin'] as Map<String, dynamic>;
      expect(byPlugin.keys, <String>['plugin.ima']);

      state.dispose();
      flow.dispose();
      platform.dispose();
    });
  });

  group('bridge reads only the injected caller bucket (node)', () {
    final shim = File(kNodeShimAsset).readAsStringSync();
    final bridge = File(kBridgeAsset).readAsStringSync();

    String runNode(String script) {
      final result = Process.runSync(
        'node',
        <String>['-e', '$bridge\n$shim\n$script'],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (result.exitCode != 0) {
        fail('node exited ${result.exitCode}: ${result.stderr}');
      }
      return (result.stdout as String).trim();
    }

    test('net.result/results ignore the shared snapshot', () {
      final out = runNode('''
        var __TODO_SNAPSHOT__ = JSON.stringify({
          httpResults: { r1: { requestId: 'r1', body: 'LEAKED' } }
        });
        var __TODO_HTTP_RESULTS__ = { r2: { requestId: 'r2', body: 'MINE' } };
        console.log(JSON.stringify({
          foreign: TodoBridge.net.result('r1'),
          own: TodoBridge.net.result('r2'),
          all: Object.keys(TodoBridge.net.results())
        }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['foreign'], isNull,
          reason: 'a shared snapshot entry must not be readable');
      expect((value['own'] as Map)['body'], 'MINE');
      expect(value['all'], <String>['r2']);
    });

    test('auth.result/results ignore the shared snapshot', () {
      final out = runNode('''
        var __TODO_SNAPSHOT__ = JSON.stringify({
          oauthResults: { s1: { requestId: 's1', code: 'LEAKED' } }
        });
        var __TODO_OAUTH_RESULTS__ = { s2: { requestId: 's2', code: 'MINE' } };
        console.log(JSON.stringify({
          foreign: TodoBridge.auth.result('s1'),
          own: TodoBridge.auth.result('s2'),
          all: Object.keys(TodoBridge.auth.results())
        }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['foreign'], isNull);
      expect((value['own'] as Map)['code'], 'MINE');
      expect(value['all'], <String>['s2']);
    });

    test('result tables are empty when the host injects nothing', () {
      final out = runNode('''
        console.log(JSON.stringify({
          net: TodoBridge.net.results(),
          auth: TodoBridge.auth.results(),
          netOne: TodoBridge.net.result('x')
        }));
      ''');
      final value = jsonDecode(out) as Map<String, dynamic>;
      expect(value['net'], <String, dynamic>{});
      expect(value['auth'], <String, dynamic>{});
      expect(value['netOne'], isNull);
    });
  });
}
