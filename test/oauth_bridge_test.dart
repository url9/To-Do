import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/oauth_service.dart';
import 'package:todo/services/storage_service.dart';

class FakePlatform implements OAuthPlatform {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('startOAuth intent opens browser and code is readable from snapshot', () async {
    final platform = FakePlatform();
    final flow = OAuthFlow(platform: platform);
    final state = AppState(
      storage: StorageService(key: 'oauth_bridge_test'),
      oauthFlow: flow,
    );

    final applied = await state.applyIntent('startOAuth', <String, dynamic>{
      'clientId': 'todo-client',
      'authUrl': 'https://login.example.com/authorize',
      'redirectScheme': 'todobridge',
      'state': 'req-1',
    });
    expect(applied, isTrue);
    expect(platform.launched, hasLength(1));
    expect(platform.launched.single, contains('redirect_uri=todobridge%3A%2F%2Foauth'));

    // No result yet — the browser is still open.
    expect(state.pluginSnapshot()['oauthResults'], isEmpty);

    platform.emit('todobridge://oauth?code=xyz&state=req-1');
    await pumpEventQueue();

    final results = state.pluginSnapshot()['oauthResults'] as Map<String, dynamic>;
    expect(results.containsKey('req-1'), isTrue);
    final entry = results['req-1'] as Map<String, dynamic>;
    expect(entry['code'], 'xyz');
    expect(entry['ok'], isTrue);

    // Malformed / mismatched intents do not throw.
    expect(await state.applyIntent('startOAuth', <String, dynamic>{}), isFalse);
    expect(await state.applyIntent('consumeOAuth', <String, dynamic>{}), isFalse);

    // Consume removes it so a code cannot be replayed.
    expect(await state.applyIntent('consumeOAuth', <String, dynamic>{'requestId': 'req-1'}), isTrue);
    expect((state.pluginSnapshot()['oauthResults'] as Map).containsKey('req-1'), isFalse);

    state.dispose();
    flow.dispose();
    platform.dispose();
  });
}
