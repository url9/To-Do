import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';

/// Covers the home-screen merge capabilities: the built-in Statistics Module
/// (a normal, folder-based plugin that cannot be uninstalled), the home-card
/// contribution point and the host capabilities newly exposed to plugins.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppState state;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    state = AppState(storage: StorageService(), pluginManager: PluginManager());
    await state.load();
  });

  group('built-in Statistics Module', () {
    test('is loaded on startup, disabled by default', () {
      final stats = state.plugins.where((p) => p.manifest.id == 'builtin.stats').toList();
      expect(stats, hasLength(1));
      expect(stats.single.builtin, isTrue);
      expect(stats.single.source, 'builtin');
      expect(stats.single.enabled, isFalse);
    });

    test('contributes a home card through the normal manifest path', () {
      final stats = state.plugins.firstWhere((p) => p.manifest.id == 'builtin.stats');
      expect(stats.manifest.homeCards, hasLength(1));
      expect(stats.manifest.homeCards.single.handler, 'render');
      expect(stats.manifest.name.get('zh'), '统计模块');
    });

    test('can be toggled on, appears in enabledHomeCards', () async {
      await state.togglePlugin('builtin.stats');
      expect(state.pluginSnapshot()['plugins'], isA<List>());
      final cards = state.enabledHomeCards;
      expect(cards, hasLength(1));
      expect(cards.single.$1.manifest.id, 'builtin.stats');
    });

    test('cannot be uninstalled', () async {
      final stats = state.plugins.firstWhere((p) => p.manifest.id == 'builtin.stats');
      await state.uninstallPlugin(stats);
      expect(state.plugins.any((p) => p.manifest.id == 'builtin.stats'), isTrue);
    });
  });

  group('expanded host API', () {
    test('snapshot exposes plugins, homeCards and todayTasks', () {
      final snap = state.pluginSnapshot();
      expect(snap.containsKey('plugins'), isTrue);
      expect(snap.containsKey('homeCards'), isTrue);
      expect(snap.containsKey('todayTasks'), isTrue);
      expect(snap['plugins'], isA<List>());
      expect((snap['plugins'] as List).any((p) => (p as Map)['builtin'] == true), isTrue);
    });

    test('togglePlugin intent toggles a plugin including built-ins', () async {
      expect(
        await state.applyIntent('togglePlugin', <String, dynamic>{'id': 'builtin.stats', 'enabled': true}),
        isTrue,
      );
      expect(state.enabledPlugins.any((p) => p.manifest.id == 'builtin.stats'), isTrue);
      expect(
        await state.applyIntent('togglePlugin', <String, dynamic>{'id': 'builtin.stats', 'enabled': false}),
        isTrue,
      );
      expect(state.enabledPlugins.any((p) => p.manifest.id == 'builtin.stats'), isFalse);
    });

    test('navigation intents emit the correct NavTarget', () async {
      final events = <NavTarget>[];
      final sub = state.navRequests.listen(events.add);
      await state.applyIntent('openSmartList', <String, dynamic>{'key': 'myDay'});
      await state.applyIntent('openList', <String, dynamic>{'listId': 'inbox'});
      await state.applyIntent('openTask', <String, dynamic>{'taskId': 'x'});
      await Future<void>.delayed(Duration.zero);
      expect(events.map((e) => e.kind), <String>['smart', 'list', 'task']);
      expect(events[0].value, 'myDay');
      expect(events[1].value, 'inbox');
      expect(events[2].value, 'x');
      await sub.cancel();
    });

    test('bad navigation args are ignored without throwing', () async {
      expect(await state.applyIntent('openSmartList', <String, dynamic>{'key': 'nope'}), isFalse);
      expect(await state.applyIntent('openList', <String, dynamic>{}), isFalse);
      expect(await state.applyIntent('openTask', <String, dynamic>{}), isFalse);
    });

    test('clearList intent unassigns a task back to Tasks', () async {
      final list = await state.addList('Work');
      final todo = await state.addTodo(title: 'Move me', listId: list.id);
      expect(state.todos.single.listId, list.id);
      expect(await state.applyIntent('clearList', <String, dynamic>{'taskId': todo.id}), isTrue);
      expect(state.todos.single.listId, AppState.unassignedListId);
    });
  });

  group('bridge API declarations', () {
    test('todo-bridge.js declares every newly exposed method', () {
      final bridge = File('assets/js/todo-bridge.js').readAsStringSync();
      for (final method in <String>[
        'plugins:',
        'homeCards:',
        'todayTasks:',
        'togglePlugin:',
        'openSmartList:',
        'openList:',
        'openTask:',
        'clearList:',
      ]) {
        expect(bridge, contains(method), reason: 'missing bridge method $method');
      }
    });

    test('built-in plugin JS uses only the public read API', () {
      final js = File('assets/plugins/stats/index.js').readAsStringSync();
      expect(js, contains("require('todo')"));
      expect(js, contains('todo.stats()'));
      expect(js, contains('todo.todayTasks()'));
    });
  });

  group('manifest parsing', () {
    test('parses homeCards from contributes', () {
      final manifest = PluginManifest.fromJson(<String, dynamic>{
        'name': 'demo',
        'version': '1.0.0',
        'main': 'index.js',
        'todoPlugin': <String, dynamic>{
          'id': 'demo',
          'displayName': <String, dynamic>{'en': 'Demo', 'zh': '演示'},
          'contributes': <String, dynamic>{
            'homeCards': <dynamic>[
              <String, dynamic>{
                'id': 'card',
                'title': <String, dynamic>{'en': 'Hi {date}', 'zh': '你好 {date}'},
                'subtitle': 'sub',
                'handler': 'render',
              },
            ],
          },
        },
      });
      expect(manifest.homeCards, hasLength(1));
      expect(manifest.homeCards.single.title.get('en'), 'Hi {date}');
      expect(manifest.toJson()['todoPlugin']['contributes']['homeCards'], isA<List>());
    });
  });
}
