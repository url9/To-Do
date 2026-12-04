import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppState state;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    state = AppState(storage: StorageService(), pluginManager: PluginManager());
    await state.load();
  });

  group('RepeatRule', () {
    test('daily advances by one day', () {
      const rule = RepeatRule(frequency: RepeatFrequency.daily);
      final next = rule.nextAfter(DateTime(2026, 12, 4, 9));
      expect(next, DateTime(2026, 12, 5, 9));
    });

    test('weekdays skip the weekend', () {
      const rule = RepeatRule(frequency: RepeatFrequency.weekdays);
      // Friday -> Monday
      final next = rule.nextAfter(DateTime(2026, 12, 4));
      expect(next!.weekday, DateTime.monday);
    });

    test('custom weekdays pick the next matching day', () {
      const rule = RepeatRule(frequency: RepeatFrequency.custom, weekdays: {1, 4});
      final next = rule.nextAfter(DateTime(2026, 12, 4)); // Friday
      expect(next!.weekday, DateTime.monday);
    });

    test('none never repeats', () {
      expect(const RepeatRule().nextAfter(DateTime(2026)), isNull);
    });
  });

  group('Todo rich fields', () {
    test('round-trips importance, My Day, reminder, repeat and steps', () {
      final todo = Todo(
        id: 'x',
        title: 'Rich',
        createdAt: DateTime(2026, 12, 4),
        isImportant: true,
        myDay: true,
        dueAt: DateTime(2026, 12, 5, 9),
        reminderAt: DateTime(2026, 12, 5, 8, 30),
        repeat: const RepeatRule(frequency: RepeatFrequency.weekly, weekdays: {1, 3}),
        steps: const [
          TodoStep(id: 's1', title: 'First', done: true),
          TodoStep(id: 's2', title: 'Second'),
        ],
        listId: 'work',
      );
      final restored = Todo.fromJson(todo.toJson());
      expect(restored.isImportant, isTrue);
      expect(restored.myDay, isTrue);
      expect(restored.reminderAt, DateTime(2026, 12, 5, 8, 30));
      expect(restored.repeat.frequency, RepeatFrequency.weekly);
      expect(restored.repeat.weekdays, {1, 3});
      expect(restored.steps.length, 2);
      expect(restored.doneSteps, 1);
      expect(restored.listId, 'work');
    });

    test('overdue detection', () {
      final overdue = Todo(
        id: 'o',
        title: 'Old',
        createdAt: DateTime(2020),
        dueAt: DateTime(2020, 1, 1),
      );
      expect(overdue.isOverdue, isTrue);
    });
  });

  group('AppState lists and smart lists', () {
    test('inbox is seeded on first launch', () {
      expect(state.listById(AppState.inboxListId), isNotNull);
    });

    test('add, rename and delete a list moves its tasks to unassigned (Tasks)', () async {
      final list = await state.addList('Work');
      await state.addTodo(title: 'Task in work', listId: list.id);
      expect(state.countForList(list.id), 1);

      await state.renameList(list.id, 'Office');
      expect(state.listName(list.id), 'Office');

      await state.deleteList(list.id);
      expect(state.listById(list.id), isNull);
      // Deleted lists drop their tasks into the Tasks smart list, not Inbox.
      expect(state.todos.single.listId, AppState.unassignedListId);
      expect(state.todosForSmartList(SmartList.tasks).length, 1);
    });

    test('inbox can be deleted and its tasks fall into Tasks', () async {
      await state.addTodo(title: 'Inbox task', listId: AppState.inboxListId);
      expect(state.listById(AppState.inboxListId), isNotNull);

      await state.deleteList(AppState.inboxListId);
      expect(state.listById(AppState.inboxListId), isNull);
      expect(state.todos.single.listId, AppState.unassignedListId);
      expect(state.todosForSmartList(SmartList.tasks).length, 1);
    });

    test('smart lists are views; unassigned tasks appear in Tasks', () async {
      await state.addTodo(title: 'My day task', myDay: true);
      await state.addTodo(title: 'Important task', isImportant: true);
      await state.addTodo(title: 'Planned task', dueAt: DateTime(2030));
      await state.addTodo(title: 'Plain task');

      // All four are unassigned, so every smart list that matches its flag
      // also collects it in Tasks.
      expect(state.todosForSmartList(SmartList.myDay).length, 1);
      expect(state.todosForSmartList(SmartList.important).length, 1);
      expect(state.todosForSmartList(SmartList.planned).length, 1);
      expect(state.todosForSmartList(SmartList.tasks).length, 4);
    });

    test('completed tasks leave the Tasks smart list', () async {
      final todo = await state.addTodo(title: 'Finish me');
      expect(state.todosForSmartList(SmartList.tasks).length, 1);
      await state.toggleTodo(todo.id);
      expect(state.todosForSmartList(SmartList.tasks).length, 0);
    });

    test('steps can be added and toggled', () async {
      final todo = await state.addTodo(title: 'With steps');
      await state.addStep(todo.id, 'Subtask');
      final stepId = state.todos.single.steps.single.id;
      await state.toggleStep(todo.id, stepId);
      expect(state.todos.single.steps.single.done, isTrue);
      await state.deleteStep(todo.id, stepId);
      expect(state.todos.single.steps, isEmpty);
    });

    test('recurring task spawns the next occurrence on completion', () async {
      final todo = await state.addTodo(
        title: 'Daily habit',
        dueAt: DateTime(2026, 12, 4, 9),
        repeat: const RepeatRule(frequency: RepeatFrequency.daily),
      );
      await state.toggleTodo(todo.id);
      expect(state.todos.length, 2);
      expect(state.todos.any((t) => t.done), isTrue);
      expect(state.todos.any((t) => !t.done && t.dueAt == DateTime(2026, 12, 5, 9)), isTrue);
    });
  });
}
