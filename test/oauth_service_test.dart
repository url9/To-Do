import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/services/oauth_service.dart';

class FakePlatform implements OAuthPlatform {
  FakePlatform({this.launchSucceeds = true});

  final bool launchSucceeds;
  final List<String> launched = <String>[];
  final StreamController<String> _callbacks = StreamController<String>.broadcast();

  @override
  Future<bool> launchUrl(String url) async {
    launched.add(url);
    return launchSucceeds;
  }

  @override
  Stream<String> get callbacks => _callbacks.stream;

  void emit(String uri) => _callbacks.add(uri);
  void dispose() => _callbacks.close();
}

void main() {
  group('OAuthFlow pure helpers', () {
    test('buildRedirectUri defaults to scheme://oauth', () {
      expect(OAuthFlow.buildRedirectUri('todobridge'), 'todobridge://oauth');
      expect(OAuthFlow.buildRedirectUri('myapp', 'callback'), 'myapp://callback');
      expect(OAuthFlow.buildRedirectUri('myapp', '/cb'), 'myapp://cb');
    });

    test('buildAuthorizationUrl includes required OAuth params', () {
      final url = OAuthFlow.buildAuthorizationUrl(
        authUrl: 'https://example.com/authorize?prompt=consent',
        clientId: 'client123',
        redirectUri: 'todobridge://oauth',
        state: 'state-abc',
        scope: 'read write',
      );
      final uri = Uri.parse(url);
      expect(uri.queryParameters['response_type'], 'code');
      expect(uri.queryParameters['client_id'], 'client123');
      expect(uri.queryParameters['redirect_uri'], 'todobridge://oauth');
      expect(uri.queryParameters['state'], 'state-abc');
      expect(uri.queryParameters['scope'], 'read write');
      // Existing query params are preserved.
      expect(uri.queryParameters['prompt'], 'consent');
    });

    test('parseCallback extracts code and state', () {
      final parsed = OAuthFlow.parseCallback('todobridge://oauth?code=abc&state=xyz');
      expect(parsed, isNotNull);
      expect(parsed!.code, 'abc');
      expect(parsed.state, 'xyz');
      expect(parsed.error, isNull);
    });

    test('parseCallback extracts error', () {
      final parsed = OAuthFlow.parseCallback('todobridge://oauth?error=access_denied&state=xyz');
      expect(parsed, isNotNull);
      expect(parsed!.error, 'access_denied');
    });

    test('parseCallback ignores URIs without code or error', () {
      expect(OAuthFlow.parseCallback('todobridge://oauth?state=xyz'), isNull);
      expect(OAuthFlow.parseCallback('not a uri'), isNull);
    });
  });

  group('OAuthFlow end-to-end', () {
    test('start opens browser and a matching callback stores the code', () async {
      final platform = FakePlatform();
      final flow = OAuthFlow(platform: platform);
      final requestId = await flow.start(
        clientId: 'cid',
        authUrl: 'https://idp.example/authorize',
        redirectScheme: 'todobridge',
        state: 'state-1',
      );
      expect(requestId, 'state-1');
      expect(platform.launched, hasLength(1));
      expect(platform.launched.single, contains('client_id=cid'));

      platform.emit('todobridge://oauth?code=the-code&state=state-1');
      await pumpEventQueue();

      final result = flow.latest['state-1'];
      expect(result, isNotNull);
      expect(result!.ok, isTrue);
      expect(result.code, 'the-code');
      expect(result.state, 'state-1');
      flow.dispose();
      platform.dispose();
    });

    test('callback with mismatched state is ignored', () async {
      final platform = FakePlatform();
      final flow = OAuthFlow(platform: platform);
      await flow.start(
        clientId: 'cid',
        authUrl: 'https://idp.example/authorize',
        redirectScheme: 'todobridge',
        state: 'expected',
      );
      platform.emit('todobridge://oauth?code=forged&state=attacker');
      await pumpEventQueue();

      expect(flow.latest, isEmpty, reason: 'forged state must not be accepted');
      flow.dispose();
      platform.dispose();
    });

    test('failed browser launch yields no request id', () async {
      final platform = FakePlatform(launchSucceeds: false);
      final flow = OAuthFlow(platform: platform);
      final requestId = await flow.start(
        clientId: 'cid',
        authUrl: 'https://idp.example/authorize',
        redirectScheme: 'todobridge',
      );
      expect(requestId, isNull);
      expect(flow.latest, isEmpty);
      flow.dispose();
      platform.dispose();
    });

    test('malformed request is rejected', () async {
      final platform = FakePlatform();
      final flow = OAuthFlow(platform: platform);
      expect(
        await flow.start(clientId: '', authUrl: 'https://x', redirectScheme: 'todobridge'),
        isNull,
      );
      expect(platform.launched, isEmpty);
      flow.dispose();
      platform.dispose();
    });

    test('consume removes a stored result to prevent replay', () async {
      final platform = FakePlatform();
      final flow = OAuthFlow(platform: platform);
      await flow.start(
        clientId: 'cid',
        authUrl: 'https://idp.example/authorize',
        redirectScheme: 'todobridge',
        state: 's',
      );
      platform.emit('todobridge://oauth?code=c&state=s');
      await pumpEventQueue();
      expect(flow.latest.containsKey('s'), isTrue);
      expect(flow.consume('s'), isTrue);
      expect(flow.latest.containsKey('s'), isFalse);
      expect(flow.consume('s'), isFalse);
      flow.dispose();
      platform.dispose();
    });

    test('results stream emits on a completed flow', () async {
      final platform = FakePlatform();
      final flow = OAuthFlow(platform: platform);
      final emitted = <OAuthResult>[];
      flow.results.listen(emitted.add);
      await flow.start(
        clientId: 'cid',
        authUrl: 'https://idp.example/authorize',
        redirectScheme: 'todobridge',
        state: 's',
      );
      platform.emit('todobridge://oauth?code=c&state=s');
      await pumpEventQueue();
      expect(emitted, hasLength(1));
      expect(emitted.single.code, 'c');
      flow.dispose();
      platform.dispose();
    });
  });
}
