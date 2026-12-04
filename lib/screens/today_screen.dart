import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/progress_ring.dart';
import 'package:todo/widgets/section_header.dart';
import 'package:todo/widgets/todo_editor_sheet.dart';
import 'package:todo/widgets/todo_tile.dart';

/// Dashboard: today's progress, plugin quick actions and today's tasks.
class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.watch<AppState>();
    final now = DateTime.now();
    final dateLabel = '${now.month}/${now.day}';
    final todayTodos = state.todos.where((t) => t.isToday).toList();
    final doneCount = todayTodos.where((t) => t.done).length;
    final progress = todayTodos.isEmpty ? 0.0 : doneCount / todayTodos.length;

    final actions = <(String, PluginAction)>[
      for (final plugin in state.enabledPlugins)
        for (final action in plugin.manifest.actions) (plugin.manifest.id, action),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(child: Text(dateLabel, style: TextStyle(color: scheme.onSurfaceVariant))),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(context),
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
          children: [
            Text(l10n.todayGreeting(dateLabel),
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.6)),
            const SizedBox(height: 4),
            Text(l10n.todaySubtitle, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                border: Border.all(color: scheme.outline),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  ProgressRing(
                    progress: progress,
                    size: 76,
                    strokeWidth: 7,
                    child: Text(
                      '${(progress * 100).round()}%',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.todayProgress,
                            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant, letterSpacing: 1)),
                        const SizedBox(height: 6),
                        Text('$doneCount / ${todayTodos.length}',
                            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(l10n.streakDays(state.streakDays),
                            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SectionHeader(title: l10n.quickActions),
            if (actions.isEmpty)
              Text(l10n.enabledOnly, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: actions.map((entry) {
                  final pluginId = entry.$1;
                  final action = entry.$2;
                  return ActionChip(
                    label: Text(action.title.get(l10n.localeName)),
                    avatar: const Icon(Icons.add, size: 14),
                    onPressed: () async {
                      await state.addTodo(
                        title: action.presetTitle.isEmpty ? action.title.get(l10n.localeName) : action.presetTitle,
                        category: TodoCategoryX.fromKey(action.category),
                        estimatedMinutes: action.estimatedMinutes,
                        // Land in My Day so the task is visible immediately.
                        myDay: true,
                        // Attribute the task to the owning plugin, not the action.
                        pluginId: pluginId,
                        meta: <String, dynamic>{'pluginCategory': action.category},
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.addTodo)),
                        );
                      }
                    },
                  );
                }).toList(),
              ),
            SectionHeader(title: l10n.todayPlan),
            if (todayTodos.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Column(
                  children: [
                    Icon(Icons.inbox_outlined, size: 40, color: scheme.onSurfaceVariant),
                    const SizedBox(height: 10),
                    Text(l10n.noTodos, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(l10n.noTodosHint,
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                  ],
                ),
              )
            else
              ...todayTodos.map(
                (todo) => TodoTile(
                  todo: todo,
                  onToggle: () => state.toggleTodo(todo.id),
                  onTap: () => _openEditor(context, existing: todo),
                  onDelete: () => state.deleteTodo(todo.id),
                  onToggleImportant: () => state.toggleImportant(todo.id),
                  onToggleMyDay: () => state.toggleMyDay(todo.id),
                  onLogTime: (minutes) =>
                      state.logMinutes(state.categoryKeyOf(todo), minutes, todoId: todo.id),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEditor(BuildContext context, {Todo? existing}) async {
    final state = context.read<AppState>();
    final result = await showModalBottomSheet<Todo>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TodoEditorSheet(existing: existing),
    );
    if (result == null) return;
    if (existing == null) {
      await state.addTodo(
        title: result.title,
        note: result.note,
        category: result.category,
        priority: result.priority,
        isImportant: result.isImportant,
        myDay: result.myDay,
        dueAt: result.dueAt,
        reminderAt: result.reminderAt,
        repeat: result.repeat,
        steps: result.steps,
        listId: result.listId,
        estimatedMinutes: result.estimatedMinutes,
        pluginId: result.pluginId,
      );
    } else {
      await state.updateTodo(result);
    }
  }
}
