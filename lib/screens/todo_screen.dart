import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/todo_editor_sheet.dart';
import 'package:todo/widgets/todo_tile.dart';

/// Full task list with category filters, search and a time logger.
class TodoScreen extends StatefulWidget {
  const TodoScreen({super.key});

  @override
  State<TodoScreen> createState() => _TodoScreenState();
}

class _TodoScreenState extends State<TodoScreen> {
  TodoCategory? _filter;
  bool _showDone = true;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.watch<AppState>();

    var todos = state.todos.where((t) => _showDone || !t.done).toList();
    if (_filter != null) todos = todos.where((t) => t.category == _filter).toList();
    if (_query.trim().isNotEmpty) {
      final q = _query.trim().toLowerCase();
      todos = todos.where((t) => t.title.toLowerCase().contains(q) || t.note.toLowerCase().contains(q)).toList();
    }
    todos.sort((a, b) => b.priority.weight.compareTo(a.priority.weight));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.navTodos),
        actions: [
          IconButton(
            tooltip: _showDone ? l10n.active : l10n.completed,
            icon: Icon(_showDone ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _showDone = !_showDone),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(context),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: TextField(
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: l10n.search,
                prefixIcon: const Icon(Icons.search),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              scrollDirection: Axis.horizontal,
              children: [
                FilterChip(
                  label: Text(l10n.all),
                  selected: _filter == null,
                  onSelected: (_) => setState(() => _filter = null),
                ),
                const SizedBox(width: 8),
                ...TodoCategory.values.map(
                  (c) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(_categoryLabel(c, l10n)),
                      selected: _filter == c,
                      onSelected: (_) => setState(() => _filter = c),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: todos.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.inbox_outlined, size: 44, color: scheme.onSurfaceVariant),
                        const SizedBox(height: 10),
                        Text(l10n.noTodos, style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(l10n.noTodosHint,
                            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
                    itemCount: todos.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: scheme.outlineVariant),
                    itemBuilder: (context, index) {
                      final todo = todos[index];
                      return TodoTile(
                        todo: todo,
                        onToggle: () => state.toggleTodo(todo.id),
                        onTap: () => _openEditor(context, existing: todo),
                        onDelete: () => state.deleteTodo(todo.id),
                        onLogTime: (minutes) => state.logMinutes(
                          state.categoryKeyOf(todo),
                          minutes,
                          todoId: todo.id,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  String _categoryLabel(TodoCategory category, AppLocalizations l10n) => l10n.categoryGeneral;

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
        dueAt: result.dueAt,
        estimatedMinutes: result.estimatedMinutes,
        pluginId: result.pluginId,
      );
    } else {
      await state.updateTodo(result);
    }
  }
}
