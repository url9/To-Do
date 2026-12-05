import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/http_service.dart';
import 'package:todo/services/storage_service.dart';

/// Minimal transport that records sends and resolves them on demand.
class FakeTransport implements HttpTransport {
  final List<HttpRequest> sent = <HttpRequest>[];
  final Map<String, Completer<HttpResponse>> _pending =
      <String, Completer<HttpResponse>>{};
  final List<String> cancelled = <String>[];

  @override
  Future<HttpResponse> send(HttpRequest request) {
    sent.add(request);
    final c = Completer<HttpResponse>();
    _pending[request.requestId] = c;
    return c.future;
  }

  void resolve(String id, {int status = 200, String body = 'ok'}) =>
      _pending.remove(id)?.complete(HttpResponse(status: status, body: body));

  @override
  void cancel(String id) {
    cancelled.add(id);
    _pending.remove(id)?.completeError('cancelled');
  }

  @override
  void cancelAll() {
    for (final id in List<String>.from(_pending.keys)) {
      cancel(id);
    }
  }

  @override
  Stream<String> stream(HttpRequest request) async* {
    final response = await send(request);
    yield response.body;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  AppState makeState(HttpGateway gateway) => AppState(
        storage: StorageService(key: 'http_bridge_test'),
        httpGateway: gateway,
      );

  Future<void> enableNetwork(AppState state) async {
    await state.load();
    if (!state.networkModuleEnabled) {
      await state.togglePlugin(AppState.networkModuleId);
    }
  }

  test('network module is off by default after load', () async {
    final gateway = HttpGateway(transport: FakeTransport());
    final state = makeState(gateway);
    await state.load();
    expect(state.networkModuleEnabled, isFalse,
        reason: 'built-in Network Module must start disabled');
    expect(gateway.enabled, isFalse,
        reason: 'gateway must mirror the disabled module');
  });

  test('httpRequest intent is rejected while the module is off', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport, enabled: false);
    final state = makeState(gateway);
    await state.load();

    final applied = await state.applyIntent('httpRequest', <String, dynamic>{
      'requestId': 'r1',
      'url': 'https://api.example.com/me',
    });
    expect(applied, isFalse);
    expect(transport.sent, isEmpty);
  });

  test('toggle module on opens gateway; request result readable from snapshot', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport);
    final state = makeState(gateway);
    await enableNetwork(state);

    expect(state.networkModuleEnabled, isTrue);
    expect(gateway.enabled, isTrue);

    final applied = await state.applyIntent('httpRequest', <String, dynamic>{
      'requestId': 'r2',
      'url': 'https://api.example.com/me',
    });
    expect(applied, isTrue);
    expect(transport.sent, hasLength(1));

    transport.resolve('r2', body: 'DONE');
    // Allow the gateway future + stream notification to settle.
    await Future<void>.delayed(Duration.zero);

    final snapshot = state.pluginSnapshot();
    final results = snapshot['httpResults'] as Map<String, dynamic>;
    expect(results.containsKey('r2'), isTrue);
    expect((results['r2'] as Map<String, dynamic>)['body'], 'DONE');
  });

  test('turning the module off cancels in-flight requests', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport);
    final state = makeState(gateway);
    await enableNetwork(state);

    await state.applyIntent('httpRequest', <String, dynamic>{
      'requestId': 'r3',
      'url': 'https://api.example.com/slow',
    });
    expect(transport.sent, hasLength(1));

    await state.togglePlugin(AppState.networkModuleId);
    expect(state.networkModuleEnabled, isFalse);
    expect(gateway.enabled, isFalse);
    expect(transport.cancelled, contains('r3'));
  });

  test('allow-list is persisted, mirrored to gateway, and survives reload', () async {
    final gateway = HttpGateway(transport: FakeTransport());
    final state = makeState(gateway);
    await state.load();
    expect(state.httpAllowedHosts, isEmpty);

    await state.setHttpAllowedHosts(<String>[' API.Example.com ', '*.other.com', 'bad host']);
    expect(state.httpAllowedHosts, <String>['api.example.com', 'other.com']);
    expect(gateway.allowedHosts, state.httpAllowedHosts);
    expect(gateway.validateUrl('https://api.example.com/x'), isNull);
    expect(gateway.validateUrl('https://elsewhere.com/x'), 'host not allowed');

    // A fresh state reading the same storage key restores the hosts.
    final reopened = makeState(HttpGateway(transport: FakeTransport()));
    await reopened.load();
    expect(reopened.httpAllowedHosts, <String>['api.example.com', 'other.com']);
  });

  test('disabling the Network Module keeps the allow-list but closes the gateway', () async {
    final gateway = HttpGateway(transport: FakeTransport());
    final state = makeState(gateway);
    await enableNetwork(state);
    await state.setHttpAllowedHosts(<String>['api.example.com']);
    expect(gateway.enabled, isTrue);

    await state.togglePlugin(AppState.networkModuleId);
    expect(gateway.enabled, isFalse);
    expect(state.httpAllowedHosts, <String>['api.example.com']);
    expect(gateway.allowedHosts, <String>['api.example.com']);
  });

  test('netCancel and netCancelAll abort gateway requests', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport);
    final state = makeState(gateway);
    await enableNetwork(state);

    await state.applyIntent('httpRequest', <String, dynamic>{
      'requestId': 'c1',
      'url': 'https://api.example.com/1',
    });
    await state.applyIntent('httpRequest', <String, dynamic>{
      'requestId': 'c2',
      'url': 'https://api.example.com/2',
    });
    expect(transport.sent, hasLength(2));

    expect(await state.applyIntent('netCancel', <String, dynamic>{'requestId': 'c1'}), isTrue);
    expect(transport.cancelled, contains('c1'));

    expect(await state.applyIntent('netCancelAll', <String, dynamic>{}), isTrue);
    expect(transport.cancelled, contains('c2'));
  });

  test('consumeHttp removes a stored HTTP result', () async {
    final transport = FakeTransport();
    final gateway = HttpGateway(transport: transport);
    final state = makeState(gateway);
    await enableNetwork(state);

    await state.applyIntent('httpRequest', <String, dynamic>{
      'requestId': 'r4',
      'url': 'https://api.example.com/x',
    });
    transport.resolve('r4');
    await Future<void>.delayed(Duration.zero);

    final applied = await state.applyIntent('consumeHttp', <String, dynamic>{
      'requestId': 'r4',
    });
    expect(applied, isTrue);
    expect(state.pluginSnapshot()['httpResults'] as Map<String, dynamic>, isEmpty);
  });
}
