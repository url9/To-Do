import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';

/// API 3.3 Storage Module contract (Dart side).
///
/// The 500MB budget is split equally among non-built-in plugins; built-ins are
/// host functionality and never consume a share. Covered here:
///  * equal-share default quota and the 500MB aggregate ceiling
///  * data + cache share one quota; cache is cleared independently
///  * privileged admin intents accept only builtin.storage (host-stamped id)
///  * settingsEntries are a live contribution and drive the Settings entry
///  * trailing-zero number formatting follows the storage convention
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppState state;

  Future<AppState> freshState() async {
    final s = AppState(storage: StorageService(), pluginManager: PluginManager());
    await s.load();
    return s;
  }

  PluginRecord external(String id, {String version = '1.0.0'}) => PluginRecord(
        manifest: PluginManifest(
          id: id,
          name: LocalizedText(en: id, zh: id),
          version: version,
          description: const LocalizedText(en: '', zh: ''),
          main: 'index.js',
          settingsEntries: <PluginSettingsEntry>[
            PluginSettingsEntry(
              id: '$id-entry',
              title: LocalizedText(en: id, zh: id),
              icon: 'storage',
              handler: 'openStorage',
            ),
          ],
        ),
        source: 'installed',
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    state = await freshState();
  });

  group('packaging', () {
    test('built-in Storage Module assets load from the declared bundle', () {
      // Regression: pubspec.yaml must declare assets/plugins/storage/* or the
      // built-in silently fails to load and the Settings entry disappears.
      final storage = state.builtinPlugins
          .where((p) => p.manifest.id == AppState.storageModuleId)
          .toList();
      expect(storage, hasLength(1));
      expect(storage.single.enabled, isTrue);
      expect(storage.single.files.containsKey('index.js'), isTrue);
      expect(storage.single.manifest.settingsEntries, hasLength(1));
    });
  });

  group('quota model', () {
    test('500MB ceiling and equal-share default over external plugins only', () async {
      expect(AppState.storageTotalLimitBytes, 500 * 1024 * 1024);
      expect(state.defaultQuotaBytes, 0, reason: 'no external plugins -> no share');

      await state.installPlugin(external('a'));
      expect(state.defaultQuotaBytes, AppState.storageTotalLimitBytes);
      expect(state.quotaFor('a'), AppState.storageTotalLimitBytes);

      await state.installPlugin(external('b'));
      expect(state.defaultQuotaBytes, AppState.storageTotalLimitBytes ~/ 2);
      expect(state.quotaFor('a'), state.defaultQuotaBytes);
      expect(state.quotaFor('b'), state.defaultQuotaBytes);
      // Built-in storage module must not consume a share.
      expect(state.quotaFor('builtin.storage'), state.defaultQuotaBytes);
    });

    test('built-ins are excluded entirely from the management overview', () async {
      await state.installPlugin(external('a'));
      final rows = state.storageOverview();
      expect(rows, hasLength(1));
      expect(rows.first['id'], 'a');
      expect(rows.any((r) => (r['id'] as String).startsWith('builtin.')), isFalse);
    });

    test('manual quota is capped so the total never exceeds 500MB', () async {
      await state.installPlugin(external('a'));
      await state.installPlugin(external('b'));
      // Raising 'a' to 300MB would make 300+250 > 500 -> rejected.
      expect(await state.setPluginQuota('a', 300 * 1024 * 1024), isFalse);
      // Lowering 'b' to 100MB frees room, then raising 'a' to 400MB succeeds.
      expect(await state.setPluginQuota('b', 100 * 1024 * 1024), isTrue);
      expect(await state.setPluginQuota('a', 400 * 1024 * 1024), isTrue);
      expect(state.totalQuotaBytes, AppState.storageTotalLimitBytes);
      expect(state.quotaFor('b'), 100 * 1024 * 1024);
      expect(state.quotaFor('a'), 400 * 1024 * 1024);
    });

    test('quota below floor or above ceiling is rejected', () async {
      await state.installPlugin(external('a'));
      expect(await state.setPluginQuota('a', 0), isFalse);
      expect(await state.setPluginQuota('a', AppState.storageTotalLimitBytes + 1), isFalse);
      expect(await state.setPluginQuota('missing', 1024 * 1024), isFalse);
    });
  });

  group('data + cache share one quota', () {
    test('cache writes are isolated and counted inside data', () async {
      await state.installPlugin(external('a'));
      expect(
        await state.applyIntent('storageCachePut', <String, dynamic>{
          '__pluginId': 'a',
          'document': <String, dynamic>{'k': 'v'},
        }),
        isTrue,
      );
      expect(state.cacheBytesFor('a'), greaterThan(0));
      final snap = state.pluginSnapshot();
      expect((snap['pluginCache'] as Map).containsKey('a'), isTrue);
      // Cache is reported inside dataBytes in the overview row.
      final row = state.storageOverview().first;
      expect(row['dataBytes'], state.cacheBytesFor('a'));
      expect(row['cacheBytes'], state.cacheBytesFor('a'));
    });

    test('clearing cache reduces data usage', () async {
      await state.installPlugin(external('a'));
      await state.applyIntent('storageCachePut', <String, dynamic>{
        '__pluginId': 'a',
        'document': <String, dynamic>{'blob': 'x' * 200},
      });
      final before = state.usageBytesFor('a');
      expect(await state.clearPluginCache('a'), isTrue);
      expect(state.usageBytesFor('a'), lessThan(before));
      expect(state.cacheBytesFor('a'), 0);
    });
  });

  group('privileged admin intents', () {
    test('only builtin.storage may change quota or clear another cache', () async {
      await state.installPlugin(external('a'));
      await state.applyIntent('storageCachePut', <String, dynamic>{
        '__pluginId': 'a',
        'document': <String, dynamic>{'k': 'v'},
      });

      // Forged caller 'a' cannot touch 'a' quota or cache via admin.
      expect(
        await state.applyIntent('storageClearCache', <String, dynamic>{
          '__pluginId': 'a',
          'pluginId': 'a',
        }),
        isFalse,
      );
      expect(state.cacheBytesFor('a'), greaterThan(0));

      // The Storage Module can.
      expect(
        await state.applyIntent('storageClearCache', <String, dynamic>{
          '__pluginId': AppState.storageModuleId,
          'pluginId': 'a',
        }),
        isTrue,
      );
      expect(state.cacheBytesFor('a'), 0);

      expect(
        await state.applyIntent('storageSetQuota', <String, dynamic>{
          '__pluginId': AppState.storageModuleId,
          'pluginId': 'a',
          'bytes': 10 * 1024 * 1024,
        }),
        isTrue,
      );
      expect(state.quotaFor('a'), 10 * 1024 * 1024);
      expect(
        await state.applyIntent('storageSetQuota', <String, dynamic>{
          '__pluginId': 'a',
          'pluginId': 'a',
          'bytes': 1024 * 1024,
        }),
        isFalse,
      );
    });
  });

  group('settingsEntries contribution', () {
    // The built-in Storage Module is enabled by default and contributes its
    // own "Storage" entry. Assert on the plugin under test, not on the whole
    // Settings page, so the presence of other contributors is irrelevant.
    List<dynamic> entriesFor(String pluginId) => state.enabledSettingsEntries
        .where((e) => e.$1.manifest.id == pluginId)
        .toList();

    test('enabled plugin contributes a live Settings entry; disabling withdraws it', () async {
      await state.installPlugin(external('a'));
      expect(entriesFor('a'), hasLength(1));
      expect(entriesFor('a').first.$2.title.get('en'), 'a');

      await state.togglePlugin('a');
      expect(entriesFor('a'), isEmpty);
      await state.togglePlugin('a');
      expect(entriesFor('a'), hasLength(1));
    });

    test('setContributions can replace settingsEntries at runtime', () async {
      await state.installPlugin(external('a'));
      final applied = await state.applyIntent('setContributions', <String, dynamic>{
        '__pluginId': 'a',
        'contributions': <String, dynamic>{
          'settingsEntries': <dynamic>[
            <String, dynamic>{
              'id': 'renamed',
              'title': <String, dynamic>{'en': 'Renamed', 'zh': '重命名'},
              'icon': 'storage',
              'handler': 'openStorage',
            },
          ],
        },
      });
      expect(applied, isTrue);
      expect(entriesFor('a').single.$2.title.get('en'), 'Renamed');
    });
  });

  group('formatMiB', () {
    test('insignificant trailing zeros are removed', () {
      expect(AppState.formatMiB(475.10), '475.1');
      expect(AppState.formatMiB(475.01), '475.01');
      expect(AppState.formatMiB(475.00), '475');
      expect(AppState.formatMiB(500.0), '500');
    });
  });
}
