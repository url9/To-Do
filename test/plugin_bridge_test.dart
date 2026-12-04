import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';

/// The host bridge (`require('todo')`) exposes a snapshot for reads and applies
/// declarative intents for writes. The JS engine needs a native QuickJS .so
/// that is absent in the VM test environment, so these tests exercise the
/// Dart-side contract (snapshot + intent applier) directly, plus a static
/// check that the JS bridge declares every documented method.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppState state;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    state = AppState(storage: StorageService(), pluginManager: PluginManager());
    await state.load();
  });

  group('snapshot', () {
    test('exposes tasks, lists, smart lists, settings and stats', () {
      final snap = state.pluginSnapshot();
      expect(snap.containsKey('tasks'), isTrue);
      expect(snap.containsKey('lists'), isTrue);
      expect((snap['smartLists'] as Map).keys,
          containsAll(<String>['myDay', 'important', 'planned', 'tasks']));
      expect((snap['settings'] as Map).containsKey('weekStartsOnMonday'), isTrue);
      expect((snap['stats'] as Map).containsKey('streakDays'), isTrue);
      expect(snap.containsKey('sessions'), isTrue);
      expect(snap.containsKey('sessionLog'), isTrue);
      expect(snap['unassignedListId'], '');
      expect(snap['inboxListId'], AppState.inboxListId);
    });

    test('smart lists in snapshot follow the Tasks semantics', () async {
      await state.addTodo(title: 'My day', myDay: true);
      await state.addTodo(title: 'Important', isImportant: true);
      await state.addTodo(title: 'Planned', dueAt: DateTime(2030));
      await state.addTodo(title: 'Plain');

      final snap = state.pluginSnapshot();
      final smart = snap['smartLists'] as Map<String, dynamic>;
      expect((smart['myDay'] as List), hasLength(1));
      expect((smart['important'] as List), hasLength(1));
      expect((smart['planned'] as List), hasLength(1));
      expect((smart['tasks'] as List), hasLength(4));
      expect((snap['tasks'] as List), hasLength(4));
    });
  });

  group('applyIntent - tasks', () {
    test('addTodo creates an unassigned My Day task', () async {
      final applied = await state.applyIntent('addTodo', <String, dynamic>{
        'title': 'Focus',
        'myDay': true,
        'isImportant': true,
        'listId': '',
      });
      expect(applied, isTrue);
      expect(state.todos, hasLength(1));
      expect(state.todos.single.title, 'Focus');
      expect(state.todos.single.myDay, isTrue);
      expect(state.todos.single.isImportant, isTrue);
      expect(state.todos.single.listId.isEmpty, isTrue);
      expect(state.todosForSmartList(SmartList.tasks), hasLength(1));
      expect(state.todosForSmartList(SmartList.myDay), hasLength(1));
    });

    test('updateTodo patches fields and clears dates on null', () async {
      final todo = await state.addTodo(
        title: 'Before',
        dueAt: DateTime(2030),
      );
      final applied = await state.applyIntent('updateTodo', <String, dynamic>{
        'id': todo.id,
        'title': 'After',
        'dueAt': null,
        'isImportant': true,
      });
      expect(applied, isTrue);
      expect(state.todos.single.title, 'After');
      expect(state.todos.single.dueAt, isNull);
      expect(state.todos.single.isImportant, isTrue);
    });

    test('toggle, important and my day intents work', () async {
      final todo = await state.addTodo(title: 'T');
      expect(await state.applyIntent('toggleMyDay', <String, dynamic>{'id': todo.id}), isTrue);
      expect(state.todos.single.myDay, isTrue);
      expect(await state.applyIntent('toggleImportant', <String, dynamic>{'id': todo.id}), isTrue);
      expect(state.todos.single.isImportant, isTrue);
      expect(await state.applyIntent('toggleTodo', <String, dynamic>{'id': todo.id}), isTrue);
      expect(state.todos.single.done, isTrue);
      expect(await state.applyIntent('deleteTodo', <String, dynamic>{'id': todo.id}), isTrue);
      expect(state.todos, isEmpty);
    });

    test('step intents add, toggle and delete', () async {
      final todo = await state.addTodo(title: 'T');
      expect(await state.applyIntent('addStep', <String, dynamic>{
        'todoId': todo.id, 'title': 'Step',
      }), isTrue);
      final step = state.todos.single.steps.single;
      expect(step.title, 'Step');
      expect(await state.applyIntent('toggleStep', <String, dynamic>{
        'todoId': todo.id, 'stepId': step.id,
      }), isTrue);
      expect(state.todos.single.steps.single.done, isTrue);
      expect(await state.applyIntent('deleteStep', <String, dynamic>{
        'todoId': todo.id, 'stepId': step.id,
      }), isTrue);
      expect(state.todos.single.steps, isEmpty);
    });
  });

  group('applyIntent - lists', () {
    test('add, rename and delete list moves tasks to Tasks', () async {
      expect(await state.applyIntent('addList', <String, dynamic>{'name': 'Work'}), isTrue);
      final list = state.lists.firstWhere((l) => l.name == 'Work');
      expect(await state.applyIntent('renameList', <String, dynamic>{
        'id': list.id, 'name': 'Office',
      }), isTrue);
      expect(state.listName(list.id), 'Office');

      await state.addTodo(title: 'In work', listId: list.id);
      expect(await state.applyIntent('deleteList', <String, dynamic>{'id': list.id}), isTrue);
      expect(state.listById(list.id), isNull);
      expect(state.todos.single.listId.isEmpty, isTrue);
      expect(state.todosForSmartList(SmartList.tasks), hasLength(1));
    });
  });

  group('applyIntent - settings & stats', () {
    test('logMinutes advances weekly stats', () async {
      expect(await state.applyIntent('logMinutes', <String, dynamic>{
        'category': 'focus', 'minutes': 45,
      }), isTrue);
      expect(state.weeklyMinutes('focus'), 45);
    });

    test('logSession records a span and feeds weekly aggregates', () async {
      final applied = await state.applyIntent('logSession', <String, dynamic>{
        'category': 'programming',
        'startAt': '09:00',
        'endAt': '10:30',
        'note': 'refactor',
      });
      expect(applied, isTrue);
      final entry = state.pluginSnapshot()['sessionLog'] as List;
      expect(entry, hasLength(1));
      expect(entry.single['startAt'], '09:00');
      expect(entry.single['minutes'], 90);
      expect(state.weeklyMinutes('programming'), 90);

      // Reversal via deleteSessionLog.
      final removed = await state.applyIntent(
          'deleteSessionLog', <String, dynamic>{'id': entry.single['id']});
      expect(removed, isTrue);
      expect(state.weeklyMinutes('programming'), 0);
    });

    test('logSession validates times and rejects malformed spans', () async {
      expect(
        await state.applyIntent('logSession', <String, dynamic>{
          'category': 'exercise', 'startAt': '10:30', 'endAt': '09:00',
        }),
        isFalse,
      ); // end before start
      expect(
        await state.applyIntent('logSession', <String, dynamic>{
          'category': 'exercise', 'startAt': '9:000', 'endAt': '10:30',
        }),
        isFalse,
      ); // malformed time
      expect(
        await state.applyIntent('logSession', <String, dynamic>{
          'startAt': '09:00', 'endAt': '10:30',
        }),
        isFalse,
      ); // missing category
    });

    test('logSession can attach to a task and delete reverses it', () async {
      final todo = await state.addTodo(title: 'Deep work', meta: const <String, dynamic>{'pluginCategory': 'programming'});
      expect(
        await state.applyIntent('logSession', <String, dynamic>{
          'category': 'programming', 'startAt': '14:00', 'endAt': '15:00', 'todoId': todo.id,
        }),
        isTrue,
      );
      expect(state.todos.single.loggedMinutes, 60);
      final entry = (state.pluginSnapshot()['sessionLog'] as List).single;
      expect(
        await state.applyIntent('deleteSessionLog', <String, dynamic>{'id': entry['id']}),
        isTrue,
      );
      expect(state.todos.single.loggedMinutes, 0);
    });

    test('preference intents update settings', () async {
      expect(await state.applyIntent('setWeekStartsOnMonday', <String, dynamic>{'value': false}), isTrue);
      expect(state.weekStartsOnMonday, isFalse);
      expect(await state.applyIntent('setLocale', <String, dynamic>{'value': 'en'}), isTrue);
      expect(state.locale.languageCode, 'en');
      expect(await state.applyIntent('setThemeMode', <String, dynamic>{'value': 'dark'}), isTrue);
      expect(state.pluginSnapshot()['settings'] as Map, containsPair('themeMode', 'dark'));
    });
  });

  group('failure isolation', () {
    test('unknown op returns false without throwing', () async {
      expect(await state.applyIntent('dropDatabase', <String, dynamic>{}), isFalse);
      expect(await state.applyIntent('addTodo', <String, dynamic>{}), isFalse);
      expect(await state.applyIntent('toggleTodo', <String, dynamic>{}), isFalse);
      expect(state.todos, isEmpty);
    });

    test('bad arg types are ignored', () async {
      expect(await state.applyIntent('setConfirmBeforeDelete', <String, dynamic>{'value': 'yes'}), isFalse);
      expect(await state.applyIntent('logMinutes', <String, dynamic>{'category': 'x', 'minutes': 'many'}), isFalse);
    });
  });

  test('bridge script declares every documented API method', () {
    final source = File('assets/js/todo-bridge.js').readAsStringSync();
    for (final method in <String>[
      'allTasks', 'task', 'allLists', 'list', 'smart', 'myDay', 'important',
      'planned', 'tasks', 'tasksInList', 'settings', 'stats', 'addTodo',
      'updateTodo', 'deleteTodo', 'toggleTodo', 'toggleImportant', 'toggleMyDay',
      'addStep', 'toggleStep', 'deleteStep', 'addList', 'renameList', 'deleteList',
      'logMinutes', 'setThemeMode', 'setLocale', 'setConfirmBeforeDelete',
      'setWeekStartsOnMonday', 'setShowEmptySmartLists', 'setNotificationsEnabled',
      'unassignedListId', 'inboxListId',
    ]) {
      expect(source, contains(method), reason: 'bridge missing method: $method');
    }
  });
}
