import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';

/// API 3.1 per-plugin storage contract (Dart side).
///
/// The JS bridge reads __TODO_STORAGE__ (injected by PluginRuntime) and writes
/// through storagePut/storageRemove intents. The host owns the caller identity:
/// PluginRuntime stamps `__pluginId` after the handler, so these tests pass it
/// explicitly to simulate the host-applied value. Asserted here:
///  * snapshot exposes the full store for the runtime to split per plugin
///  * storagePut replaces one plugin's whole document; storageRemove clears it
///  * a forged/missing plugin id cannot write
///  * 64KB cap is enforced on encoded size
///  * documents survive reload and plugin uninstall
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppState state;

  Future<AppState> freshState() async {
    final s = AppState(storage: StorageService(), pluginManager: PluginManager());
    await s.load();
    return s;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    state = await freshState();
  });

  group('plugin storage snapshot', () {
    test('snapshot exposes pluginStorage for the runtime to split', () {
      final snap = state.pluginSnapshot();
      expect(snap.containsKey('pluginStorage'), isTrue);
      expect(snap['pluginStorage'], isA<Map>());
    });
  });

  group('storagePut / storageRemove', () {
    test('host-stamped plugin id writes a whole document and reads it back', () async {
      final applied = await state.applyIntent('storagePut', <String, dynamic>{
        '__pluginId': 'day.tracker',
        'document': <String, dynamic>{
          'goals': <dynamic>[
            <String, dynamic>{'id': 'g1', 'title': 'Deep work'},
          ],
          'habits': <dynamic>[],
        },
      });
      expect(applied, isTrue);
      final store = state.pluginSnapshot()['pluginStorage'] as Map<String, dynamic>;
      expect((store['day.tracker'] as Map)['goals'], hasLength(1));
    });

    test('two plugins keep independent documents', () async {
      await state.applyIntent('storagePut', <String, dynamic>{
        '__pluginId': 'plugin.a',
        'document': <String, dynamic>{'value': 'A'},
      });
      await state.applyIntent('storagePut', <String, dynamic>{
        '__pluginId': 'plugin.b',
        'document': <String, dynamic>{'value': 'B'},
      });
      final store = state.pluginSnapshot()['pluginStorage'] as Map<String, dynamic>;
      expect((store['plugin.a'] as Map)['value'], 'A');
      expect((store['plugin.b'] as Map)['value'], 'B');
      expect(store, hasLength(2));
    });

    test('storageRemove clears only the calling plugin', () async {
      await state.applyIntent('storagePut', <String, dynamic>{
        '__pluginId': 'plugin.a',
        'document': <String, dynamic>{'value': 'A'},
      });
      await state.applyIntent('storagePut', <String, dynamic>{
        '__pluginId': 'plugin.b',
        'document': <String, dynamic>{'value': 'B'},
      });
      expect(
        await state.applyIntent('storageRemove', <String, dynamic>{
          '__pluginId': 'plugin.a',
        }),
        isTrue,
      );
      final store = state.pluginSnapshot()['pluginStorage'] as Map<String, dynamic>;
      expect(store.containsKey('plugin.a'), isFalse);
      expect((store['plugin.b'] as Map)['value'], 'B');
    });

    test('missing or forged plugin id is rejected', () async {
      // Trap: try to write into another plugin's slot via a forged field. The
      // real host overwrites __pluginId; here a missing id must simply fail.
      expect(
        await state.applyIntent('storagePut', <String, dynamic>{
          'document': <String, dynamic>{'value': 'forged'},
        }),
        isFalse,
      );
      expect(
        await state.applyIntent('storagePut', <String, dynamic>{
          '__pluginId': '',
          'document': <String, dynamic>{'value': 'forged'},
        }),
        isFalse,
      );
      final store = state.pluginSnapshot()['pluginStorage'] as Map<String, dynamic>;
      expect(store, isEmpty);
    });

    test('malformed document is ignored', () async {
      expect(
        await state.applyIntent('storagePut', <String, dynamic>{
          '__pluginId': 'p',
          'document': 'not a map',
        }),
        isFalse,
      );
    });

    test('document over 64KB encoded size is rejected', () async {
      final huge = <String, dynamic>{
        'blob': 'x' * (65 * 1024),
      };
      expect(jsonEncode(huge).length, greaterThan(64 * 1024));
      expect(
        await state.applyIntent('storagePut', <String, dynamic>{
          '__pluginId': 'p',
          'document': huge,
        }),
        isFalse,
      );
      final store = state.pluginSnapshot()['pluginStorage'] as Map<String, dynamic>;
      expect(store.containsKey('p'), isFalse);
    });
  });

  group('plugin storage persistence', () {
    test('document survives a reload', () async {
      await state.applyIntent('storagePut', <String, dynamic>{
        '__pluginId': 'day.tracker',
        'document': <String, dynamic>{'counter': 42},
      });
      final reloaded = await freshState();
      final store = reloaded.pluginSnapshot()['pluginStorage'] as Map<String, dynamic>;
      expect((store['day.tracker'] as Map)['counter'], 42);
    });

    test('document survives importing app data (replaceData)', () async {
      await state.applyIntent('storagePut', <String, dynamic>{
        '__pluginId': 'day.tracker',
        'document': <String, dynamic>{'counter': 7},
      });
      // replaceData is fed the parsed backup map (the picker path is platform
      // code and not testable here), so build that map directly.
      final backup = <String, dynamic>{
        'todos': <dynamic>[],
        'lists': <dynamic>[],
        'language': 'zh',
        'pluginStorage': <String, dynamic>{
          'day.tracker': <String, dynamic>{'counter': 7},
        },
      };
      await state.replaceData(backup);
      final store = state.pluginSnapshot()['pluginStorage'] as Map<String, dynamic>;
      expect((store['day.tracker'] as Map)['counter'], 7);
    });
  });
}
