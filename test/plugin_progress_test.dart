import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';

/// Plugin quick actions own a category key. The core app keeps a single
/// neutral category, so the plugin key must travel with the task; otherwise
/// the plugin tab always reports zero progress.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppState state;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    state = AppState(
      storage: StorageService(),
      pluginManager: PluginManager(),
    );
    await state.load();
  });

  test('plugin quick action task keeps the plugin category', () async {
    await state.addTodo(
      title: 'Deep work session',
      pluginId: 'focus-action',
      meta: const <String, dynamic>{'pluginCategory': 'programming'},
    );
    expect(state.todos.single.pluginCategory, 'programming');
    expect(state.categoryKeyOf(state.todos.single), 'programming');
  });

  test('logging time advances the plugin goal, not the core category', () async {
    await state.addTodo(
      title: 'Deep work session',
      pluginId: 'focus-action',
      meta: const <String, dynamic>{'pluginCategory': 'programming'},
    );
    await state.logMinutes('programming', 45, todoId: state.todos.single.id);
    expect(state.weeklyMinutes('programming'), 45);
    expect(state.weeklyMinutes('general'), 0);
  });

  test('a core task still counts towards the core category', () async {
    await state.addTodo(title: 'Plain task');
    await state.logMinutes('general', 30, todoId: state.todos.single.id);
    expect(state.weeklyMinutes('general'), 30);
    expect(state.weeklyMinutes('programming'), 0);
  });

  test('a plugin task never leaks into the core category', () async {
    await state.addTodo(
      title: 'Deep work session',
      pluginId: 'focus-action',
      meta: const <String, dynamic>{'pluginCategory': 'programming'},
    );
    await state.logMinutes('programming', 60, todoId: state.todos.single.id);
    expect(state.weeklyMinutes('programming'), 60);
    expect(state.weeklyMinutes('general'), 0);
  });

  test('a task without a plugin category has no plugin category', () {
    final todo = Todo(id: 'x', title: 'Plain', createdAt: DateTime(2026));
    expect(todo.pluginCategory, isNull);
  });
}
