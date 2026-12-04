import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/todo_editor_sheet.dart';
import 'package:todo/widgets/todo_tile.dart';

enum _SortBy { importance, dueDate, title, created }

/// A task list page pushed on top of the home screen. It shows either a smart
/// list or a custom list, has a back arrow, and slides in from the right.
class TaskListScreen extends StatefulWidget {
  const TaskListScreen({super.key, required this.target});

  final NavTarget target;

  @override
  State<TaskListScreen> createState() => _TaskListScreenState();
}

class _TaskListScreenState extends State<TaskListScreen> {
  bool _showDone = true;
  String _query = '';
  _SortBy _sortBy = _SortBy.importance;

  SmartList? get _smart => widget.target.kind == 'smart'
      ? SmartList.values.firstWhere(
          (s) => s.name == widget.target.value,
          orElse: () => SmartList.tasks,
        )
      : null;

  String? get _listId => widget.target.kind == 'list' ? widget.target.value : null;

  bool get _isSearch => widget.target.kind == 'search';

  /// `compose` targets are pushed by the public `openCompose` API (e.g. the
  /// quick-actions tray). They open the editor immediately, then pop on done.
  bool get _isCompose => widget.target.kind == 'compose';

  @override
  void initState() {
    super.initState();
    if (_isCompose) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openComposeFromTarget());
    }
  }

  Future<void> _openComposeFromTarget() async {
    if (!mounted) return;
    final parts = widget.target.value.split('|');
    final listId = parts.isNotEmpty && parts.first.isNotEmpty
        ? parts.first
        : AppState.unassignedListId;
    final preset = parts.length > 1 ? parts[1] : '';
    await _openEditor(
      context,
      listId: listId,
      presetMyDay: preset == 'myDay',
      presetImportant: preset == 'important',
    );
    if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.watch<AppState>();

    final title = _isSearch
        ? l10n.searchHint
        : _listId != null
            ? state.listName(_listId!)
            : _smartTitle(_smart ?? SmartList.tasks, l10n);

    var todos = _currentTasks(state);
    if (_isSearch) {
      // Search spans all tasks regardless of view.
      todos = state.todos.toList();
    }
    if (_query.trim().isNotEmpty) {
      final q = _query.trim().toLowerCase();
      todos = todos.where((t) => t.title.toLowerCase().contains(q) || t.note.toLowerCase().contains(q)).toList();
    }
    _sortTodos(todos, _sortBy);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: l10n.back,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(title),
        actions: [
          PopupMenuButton<_SortBy>(
            icon: const Icon(Icons.sort),
            tooltip: l10n.sortBy,
            onSelected: (v) => setState(() => _sortBy = v),
            itemBuilder: (_) => [
              PopupMenuItem(value: _SortBy.importance, child: Text(l10n.sortImportance)),
              PopupMenuItem(value: _SortBy.dueDate, child: Text(l10n.sortDueDate)),
              PopupMenuItem(value: _SortBy.title, child: Text(l10n.sortTitle)),
              PopupMenuItem(value: _SortBy.created, child: Text(l10n.sortCreated)),
            ],
          ),
          IconButton(
            tooltip: _showDone ? l10n.hideCompleted : l10n.showCompleted,
            icon: Icon(_showDone ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _showDone = !_showDone),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _addFromCurrentView(),
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: l10n.searchHint,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _query = '')),
                ),
              ),
            ),
            Expanded(
              child: todos.isEmpty
                  ? _emptyState(l10n, scheme)
                  : _buildGroupedList(todos, state, l10n, scheme),
            ),
          ],
        ),
      ),
    );
  }

  List<Todo> _currentTasks(AppState state) {
    if (_isSearch) return state.todos.toList();
    if (_listId != null) {
      final tasks = state.todosForList(_listId!);
      return _showDone ? tasks : tasks.where((t) => !t.done).toList();
    }
    return state.todosForSmartList(_smart ?? SmartList.tasks);
  }

  String _smartTitle(SmartList list, AppLocalizations l10n) => switch (list) {
        SmartList.myDay => l10n.smartMyDay,
        SmartList.important => l10n.smartImportant,
        SmartList.planned => l10n.smartPlanned,
        SmartList.tasks => l10n.smartTasks,
      };

  void _sortTodos(List<Todo> todos, _SortBy sortBy) {
    switch (sortBy) {
      case _SortBy.importance:
        todos.sort((a, b) {
          if (a.isImportant != b.isImportant) return a.isImportant ? -1 : 1;
          final pri = b.priority.weight.compareTo(a.priority.weight);
          if (pri != 0) return pri;
          return b.createdAt.compareTo(a.createdAt);
        });
      case _SortBy.dueDate:
        todos.sort((a, b) {
          if (a.dueAt == null && b.dueAt == null) return b.createdAt.compareTo(a.createdAt);
          if (a.dueAt == null) return 1;
          if (b.dueAt == null) return -1;
          return a.dueAt!.compareTo(b.dueAt!);
        });
      case _SortBy.title:
        todos.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case _SortBy.created:
        todos.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
  }

  Widget _emptyState(AppLocalizations l10n, ColorScheme scheme) {
    final icon = _listId != null ? Icons.list_alt : Icons.check_circle_outline;
    final hint = _listId != null
        ? l10n.allDoneHint
        : switch (_smart ?? SmartList.tasks) {
            SmartList.myDay => l10n.myDayEmptyHint,
            SmartList.important => l10n.importantEmptyHint,
            SmartList.planned => l10n.plannedEmptyHint,
            SmartList.tasks => l10n.tasksEmptyHint,
          };
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(l10n.allDone, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
            const SizedBox(height: 6),
            Text(hint, textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupedList(List<Todo> todos, AppState state, AppLocalizations l10n, ColorScheme scheme) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
      itemCount: todos.length,
      itemBuilder: (_, i) => _tile(todos[i], state, scheme),
    );
  }

  Widget _tile(Todo todo, AppState state, ColorScheme scheme) {
    return TodoTile(
      todo: todo,
      onToggle: () => state.toggleTodo(todo.id),
      onTap: () => _openEditor(context, existing: todo, listId: todo.listId),
      onDelete: () => state.deleteTodo(todo.id),
      onToggleImportant: () => state.toggleImportant(todo.id),
      onToggleMyDay: () => state.toggleMyDay(todo.id),
      onLogTime: (minutes) => state.logMinutes(state.categoryKeyOf(todo), minutes, todoId: todo.id),
    );
  }

  void _addFromCurrentView() {
    if (_listId != null) {
      _openEditor(context, listId: _listId!);
      return;
    }
    final smart = _smart ?? SmartList.tasks;
    final now = DateTime.now();
    _openEditor(
      context,
      listId: AppState.unassignedListId,
      presetMyDay: smart == SmartList.myDay,
      presetImportant: smart == SmartList.important,
      presetDueAt: smart == SmartList.planned ? DateTime(now.year, now.month, now.day, 9) : null,
    );
  }

  Future<void> _openEditor(
    BuildContext context, {
    Todo? existing,
    required String listId,
    bool presetMyDay = false,
    bool presetImportant = false,
    DateTime? presetDueAt,
  }) async {
    final state = context.read<AppState>();
    final result = await showModalBottomSheet<Todo>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TodoEditorSheet(
        existing: existing,
        defaultListId: listId,
        presetMyDay: presetMyDay,
        presetImportant: presetImportant,
        presetDueAt: presetDueAt,
      ),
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
