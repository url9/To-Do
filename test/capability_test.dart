import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/plugin_file_service.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/secure_store_service.dart';
import 'package:todo/services/storage_service.dart';

/// A platform capability that is missing must degrade, not crash, and a plugin
/// must be able to probe it. Notifications must honour the user's switch and
/// the user's language.
class _MemSecureBackend implements SecureStoreBackend {
  final Map<String, String> values = <String, String>{};

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<Set<String>> keys() async => values.keys.toSet();
}

class _BrokenSecureBackend implements SecureStoreBackend {
  @override
  Future<void> write(String key, String value) async =>
      throw MissingPluginException('no secure storage on this platform');

  @override
  Future<String?> read(String key) async =>
      throw MissingPluginException('no secure storage on this platform');

  @override
  Future<void> delete(String key) async =>
      throw MissingPluginException('no secure storage on this platform');

  @override
  Future<Set<String>> keys() async =>
      throw MissingPluginException('no secure storage on this platform');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});

  group('secure store degrades when the platform has no keystore', () {
    test('every operation fails closed instead of throwing', () async {
      final store = SecureStoreService(backend: _BrokenSecureBackend());

      expect(await store.probe(), isFalse);
      expect(store.available, isFalse);
      expect(await store.set('p1', 'imaApiKey', 'SECRET'), isFalse);
      expect(await store.remove('p1', 'imaApiKey'), isFalse);
      expect(await store.get('p1', 'imaApiKey'), isNull);
      expect(await store.names('p1'), isEmpty);
      expect(await store.resolve('p1', <String, String>{'h': 'imaApiKey'}), isEmpty);
    });

    test('a working backend stays available and reports success', () async {
      final store = SecureStoreService(backend: _MemSecureBackend());

      expect(await store.probe(), isTrue);
      expect(await store.set('p1', 'imaApiKey', 'SECRET'), isTrue);
      expect(await store.get('p1', 'imaApiKey'), 'SECRET');
      expect(await store.names('p1'), <String>{'imaApiKey'});
      expect(await store.remove('p1', 'imaApiKey'), isTrue);
      expect(store.available, isTrue);
    });
  });

  group('file picker degrades when its plugin is missing', () {
    test('pick reports the failure and flips availability', () async {
      final dir = await Directory.systemTemp.createTemp('capability_files');
      final service = PluginFileService(
        root: Directory('${dir.path}/handles'),
        picker: (opts) async => throw MissingPluginException('no picker'),
      );

      expect(service.available, isTrue);
      final result = await service.pick('p1', <String, dynamic>{});
      expect(result['cancelled'], isTrue);
      expect(result['files'], isEmpty);
      expect(result['error'], 'file picker unavailable');
      expect(service.available, isFalse);

      await dir.delete(recursive: true);
    });
  });

  group('AppState capabilities and notifications', () {
    test('capabilities reflect the keystore and the user switches', () async {
      final state = AppState(
        storage: StorageService(key: 'capability_state'),
        jobStorage: StorageService(key: 'capability_jobs'),
        pluginManager: PluginManager(),
        secureStore: SecureStoreService(backend: _BrokenSecureBackend()),
      );
      await state.load();

      final caps = state.pluginSnapshot()['capabilities'] as Map;
      expect(caps['secrets'], isFalse);
      expect(caps['files'], isTrue);
      expect(caps['jobs'], isTrue);
      expect(caps['network'], state.networkModuleEnabled);

      await state.setNotificationsEnabled(false);
      expect((state.pluginSnapshot()['capabilities'] as Map)['notifications'], isFalse);
    });

    test('notify.show is gated by the Notifications switch, clear is not',
        () async {
      final state = AppState(
        storage: StorageService(key: 'capability_state2'),
        jobStorage: StorageService(key: 'capability_jobs2'),
        pluginManager: PluginManager(),
      );
      await state.load();
      final seen = <PluginNotification>[];
      final sub = state.notifications.listen(seen.add);

      await state.setNotificationsEnabled(false);
      expect(
        await state.applyIntent('notifyShow', <String, dynamic>{
          '__pluginId': 'p1',
          'id': 'n1',
          'title': 'Uploading',
          'body': '2/5',
        }),
        isFalse,
      );
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);

      // A previously shown surface can always be dismissed.
      expect(
        await state.applyIntent('notifyClear', <String, dynamic>{
          '__pluginId': 'p1',
          'id': 'n1',
        }),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      expect(seen.single.clear, isTrue);

      await state.setNotificationsEnabled(true);
      expect(
        await state.applyIntent('notifyShow', <String, dynamic>{
          '__pluginId': 'p1',
          'id': 'n1',
          'title': 'Uploading',
          'body': '2/5',
        }),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      expect(seen.last.title, 'Uploading');

      await sub.cancel();
    });

    test('a failed secret write reports failure and tells the user, localized',
        () async {
      final state = AppState(
        storage: StorageService(key: 'capability_state3'),
        jobStorage: StorageService(key: 'capability_jobs3'),
        pluginManager: PluginManager(),
        secureStore: SecureStoreService(backend: _BrokenSecureBackend()),
      );
      await state.load();
      final seen = <PluginNotification>[];
      final sub = state.notifications.listen(seen.add);

      expect(
        await state.applyIntent('secretsSet', <String, dynamic>{
          '__pluginId': 'p1',
          'name': 'imaApiKey',
          'value': 'SECRET',
        }),
        isFalse,
      );
      await Future<void>.delayed(Duration.zero);

      final zh = lookupAppLocalizations(const Locale('zh'));
      expect(seen.single.title, zh.secretStoreUnavailableTitle);
      expect(seen.single.body, zh.secretStoreUnavailableBody);
      // The value never appears anywhere in the snapshot.
      expect(jsonEncode(state.pluginSnapshot()), isNot(contains('SECRET')));

      // An unsupported locale falls back to English rather than crashing.
      await state.setLocale(const Locale('fr'));
      await state.applyIntent('secretsSet', <String, dynamic>{
        '__pluginId': 'p1',
        'name': 'other',
        'value': 'SECRET',
      });
      await Future<void>.delayed(Duration.zero);
      final en = lookupAppLocalizations(const Locale('en'));
      expect(seen.last.title, en.secretStoreUnavailableTitle);

      await sub.cancel();
    });
  });

  group('bridge capabilities namespace', () {
    test('get() and has() read the host snapshot', () {
      final bridge = File('assets/bridge/todo-bridge.js').readAsStringSync();
      final shim = File('assets/bridge/node-shim.js').readAsStringSync();
      final result = Process.runSync(
        'node',
        <String>[
          '-e',
          '$bridge\n$shim\n'
              '''
              global.__TODO_SNAPSHOT__ = { capabilities: { secrets: false, files: true, network: true } };
              console.log(JSON.stringify({
                get: TodoBridge.capabilities.get(),
                secrets: TodoBridge.capabilities.has('secrets'),
                files: TodoBridge.capabilities.has('files'),
                unknown: TodoBridge.capabilities.has('timeTravel')
              }));
              ''',
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (result.exitCode != 0) fail('node exited ${result.exitCode}: ${result.stderr}');
      final value = jsonDecode((result.stdout as String).trim()) as Map<String, dynamic>;
      expect(value['get'], <String, dynamic>{'secrets': false, 'files': true, 'network': true});
      expect(value['secrets'], isFalse);
      expect(value['files'], isTrue);
      expect(value['unknown'], isFalse);
    });

    test('an absent capabilities map yields false, never a crash', () {
      final bridge = File('assets/bridge/todo-bridge.js').readAsStringSync();
      final shim = File('assets/bridge/node-shim.js').readAsStringSync();
      final result = Process.runSync(
        'node',
        <String>[
          '-e',
          '$bridge\n$shim\n'
              '''
              console.log(JSON.stringify({
                get: TodoBridge.capabilities.get(),
                secrets: TodoBridge.capabilities.has('secrets')
              }));
              ''',
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (result.exitCode != 0) fail('node exited ${result.exitCode}: ${result.stderr}');
      final value = jsonDecode((result.stdout as String).trim()) as Map<String, dynamic>;
      expect(value['get'], <String, dynamic>{});
      expect(value['secrets'], isFalse);
    });
  });
}
