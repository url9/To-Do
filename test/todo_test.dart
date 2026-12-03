import 'package:flutter_test/flutter_test.dart';
import 'package:todo/models/todo.dart';

void main() {
  group('Todo', () {
    test('round-trips through JSON', () {
      final todo = Todo(
        id: 'abc',
        title: 'Focused task',
        category: TodoCategory.general,
        priority: TodoPriority.high,
        estimatedMinutes: 90,
        loggedMinutes: 30,
        createdAt: DateTime(2026, 12, 3),
      );
      final restored = Todo.fromJson(todo.toJson());
      expect(restored.id, todo.id);
      expect(restored.category, TodoCategory.general);
      expect(restored.loggedMinutes, 30);
    });

    test('copyWith clears due date when requested', () {
      final todo = Todo(
        id: 'a',
        title: 'Task',
        createdAt: DateTime.now(),
        dueAt: DateTime(2026, 12, 3),
      );
      expect(todo.copyWith(clearDueAt: true).dueAt, isNull);
    });
  });
}
