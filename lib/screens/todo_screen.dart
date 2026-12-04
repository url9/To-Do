import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/todo_editor_sheet.dart';
import 'package:todo/widgets/todo_tile.dart';

enum _SortBy { importance, dueDate, title, created }
enum _GroupBy { none, list, priority }

/// Full task center with a navigation drawer hosting smart lists and custom
/// lists, plus search, sort and grouping.
class TodoScreen extends StatefulWidget {
  const TodoScreen({super.key});

  @override
  State<TodoScreen> createState() => _TodoScreenState();
}

class _TodoScreenState extends State<TodoScreen> {
  SmartList? _smart = SmartList.tasks;
  String? _listId;
  bool _showDone = true;
  String _query = '';
  _SortBy _sortBy = _SortBy.importance;
  _GroupBy _groupBy = _GroupBy.none;

  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.watch<AppState>();

    final title = _listId != null
        ? state.listName(_listId!)
        : _smartTitle(_smart!, l10n);

    var todos = _currentTasks(state);
    if (_query.trim().isNotEmpty) {
      final q = _query.trim().toLowerCase();
      todos = todos.where((t) => t.title.toLowerCase().contains(q) || t.note.toLowerCase().contains(q)).toList();
    }
    _sortTodos(todos, _sortBy);

    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.menu),
          onPressed: () => _scaffoldKey.currentState?.openDrawer(),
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
          PopupMenuButton<_GroupBy>(
            icon: const Icon(Icons.group_work_outlined),
            tooltip: l10n.groupBy,
            onSelected: (v) => setState(() => _groupBy = v),
            itemBuilder: (_) => [
              PopupMenuItem(value: _GroupBy.none, child: Text(l10n.groupNone)),
              PopupMenuItem(value: _GroupBy.list, child: Text(l10n.listLabel)),
              PopupMenuItem(value: _GroupBy.priority, child: Text(l10n.sortImportance)),
            ],
          ),
          IconButton(
            tooltip: _showDone ? l10n.hideCompleted : l10n.showCompleted,
            icon: Icon(_showDone ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _showDone = !_showDone),
          ),
        ],
      ),
      drawer: _buildDrawer(state, l10n),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _addFromCurrentView(),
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
    );
  }

  // ---------------------------------------------------------------------------
  // Data selection
  // ---------------------------------------------------------------------------

  List<Todo> _currentTasks(AppState state) {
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

  /// Icons follow the Microsoft To Do set: sun for My Day, star for Important,
  /// calendar for Planned and the check-circle for Tasks. All are Material
  /// icons (never emoji) so they stay monochrome and theme-aware.
  IconData _smartIcon(SmartList list) => switch (list) {
        SmartList.myDay => Icons.wb_sunny_outlined,
        SmartList.important => Icons.star_border,
        SmartList.planned => Icons.calendar_month_outlined,
        SmartList.tasks => Icons.check_circle_outline,
      };

  IconData _listIcon(String icon) => switch (icon) {
        'star' => Icons.star_border,
        'work' => Icons.work_outline,
        'home' => Icons.home_outlined,
        'heart' => Icons.favorite_border,
        'school' => Icons.school_outlined,
        'inbox' => Icons.inbox_outlined,
        _ => Icons.list_alt,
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

  // ---------------------------------------------------------------------------
  // Drawer
  // ---------------------------------------------------------------------------

  Widget _buildDrawer(AppState state, AppLocalizations l10n) {
    final scheme = Theme.of(context).colorScheme;
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: scheme.onSurface,
                    child: Icon(Icons.check, color: scheme.surface),
                  ),
                  const SizedBox(width: 12),
                  Text(l10n.appTitle, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  _drawerSection(l10n.smartLists),
                  for (final smart in SmartList.values)
                    _drawerItem(
                      selected: _listId == null && _smart == smart,
                      icon: _smartIcon(smart),
                      label: _smartTitle(smart, l10n),
                      count: state.countForSmartList(smart),
                      showCount: state.showEmptySmartLists || state.countForSmartList(smart) > 0,
                      onTap: () {
                        setState(() {
                          _smart = smart;
                          _listId = null;
                        });
                        Navigator.pop(context);
                      },
                    ),
                  const Divider(),
                  _drawerSection(l10n.myLists),
                  for (final list in state.sortedLists)
                    _drawerItem(
                      selected: _listId == list.id,
                      icon: _listIcon(list.icon),
                      label: list.name,
                      count: state.countForList(list.id),
                      showCount: true,
                      onTap: () {
                        setState(() => _listId = list.id);
                        Navigator.pop(context);
                      },
                      onLongPress: () => _showListOptions(context, list),
                    ),
                  ListTile(
                    leading: const Icon(Icons.add),
                    title: Text(l10n.newList),
                    onTap: () {
                      Navigator.pop(context);
                      _showListDialog(context);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _drawerSection(String title) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Text(title.toUpperCase(),
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: scheme.onSurfaceVariant)),
    );
  }

  Widget _drawerItem({
    required bool selected,
    required IconData icon,
    required String label,
    required int count,
    required bool showCount,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    if (!showCount) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      selected: selected,
      selectedTileColor: scheme.surfaceContainerHighest,
      leading: Icon(icon, color: selected ? scheme.primary : null),
      title: Text(label, style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.normal)),
      trailing: count > 0
          ? Text('$count', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))
          : null,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }

  // ---------------------------------------------------------------------------
  // List rendering
  // ---------------------------------------------------------------------------

  Widget _emptyState(AppLocalizations l10n, ColorScheme scheme) {
    final icon = _listId != null ? Icons.list_alt : _smartIcon(_smart ?? SmartList.tasks);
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
            Text(hint,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupedList(List<Todo> todos, AppState state, AppLocalizations l10n, ColorScheme scheme) {
    if (_groupBy == _GroupBy.none) {
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
        itemCount: todos.length,
        itemBuilder: (_, i) => _tile(todos[i], state, scheme),
      );
    }

    final groups = <String, List<Todo>>{};
    for (final todo in todos) {
      late String key;
      if (_groupBy == _GroupBy.list) {
        key = todo.listId.isEmpty ? l10n.smartTasks : state.listName(todo.listId);
      } else {
        key = switch (todo.priority) {
          TodoPriority.high => l10n.priorityHigh,
          TodoPriority.normal => l10n.priorityNormal,
          TodoPriority.low => l10n.priorityLow,
        };
      }
      (groups[key] ??= <Todo>[]).add(todo);
    }

    final entries = groups.entries.toList();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
      itemCount: entries.length,
      itemBuilder: (_, gi) {
        final entry = entries[gi];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.flag_outlined, size: 14, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Text(entry.key.toUpperCase(),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant)),
                  const SizedBox(width: 6),
                  Text('${entry.value.length}', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            ...entry.value.map((t) => _tile(t, state, scheme)),
          ],
        );
      },
    );
  }

  Widget _tile(Todo todo, AppState state, ColorScheme scheme) {
    return TodoTile(
      todo: todo,
      onToggle: () => state.toggleTodo(todo.id),
      onTap: () => _openEditor(context, existing: todo, listId: todo.listId),
      onDelete: () => _confirmDelete(context, todo, state),
      onToggleImportant: () => state.toggleImportant(todo.id),
      onToggleMyDay: () => state.toggleMyDay(todo.id),
      onLogTime: (minutes) => state.logMinutes(state.categoryKeyOf(todo), minutes, todoId: todo.id),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Todo todo, AppState state) async {
    final l10n = AppLocalizations.of(context);
    if (state.confirmBeforeDelete) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.deleteTodo),
          content: Text(todo.title),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.delete)),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await state.deleteTodo(todo.id);
  }

  // ---------------------------------------------------------------------------
  // Dialogs
  // ---------------------------------------------------------------------------

  Future<void> _showListDialog(BuildContext context, {TodoList? existing}) async {
    final l10n = AppLocalizations.of(context);
    final state = context.read<AppState>();
    final controller = TextEditingController(text: existing?.name ?? '');
    var accent = existing?.accent ?? 0;

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? l10n.newList : l10n.editList),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(labelText: l10n.listNameLabel),
              ),
              const SizedBox(height: 16),
              Text(l10n.listColor, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: List.generate(5, (i) {
                  return GestureDetector(
                    onTap: () => setDialogState(() => accent = i),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _accentColor(i),
                        border: Border.all(
                          color: accent == i ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(existing == null ? l10n.create : l10n.rename),
            ),
          ],
        ),
      ),
    );

    if (result != true) return;
    final name = controller.text.trim();
    if (name.isEmpty) return;
    if (existing == null) {
      final list = await state.addList(name, accent: accent);
      setState(() {
        _listId = list.id;
        _smart = null;
      });
    } else {
      await state.renameList(existing.id, name);
      await state.updateListAccent(existing.id, accent);
    }
  }

  Color _accentColor(int index) {
    // Monochrome-friendly accents: grayscale + hatch-like distinct shades.
    const shades = <Color>[
      Color(0xFF212121),
      Color(0xFF616161),
      Color(0xFF9E9E9E),
      Color(0xFFBDBDBD),
      Color(0xFFE0E0E0),
    ];
    return shades[index % shades.length];
  }

  Future<void> _showListOptions(BuildContext context, TodoList list) async {
    final l10n = AppLocalizations.of(context);
    final state = context.read<AppState>();
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.rename),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.copy_outlined),
              title: Text(l10n.duplicate),
              onTap: () => Navigator.pop(context, 'duplicate'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(l10n.deleteList),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (action == 'rename') {
      await _showListDialog(context, existing: list);
    } else if (action == 'duplicate') {
      await state.duplicateList(list.id);
    } else if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.deleteList),
          content: Text(l10n.deleteListConfirm),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.delete)),
          ],
        ),
      );
      if (confirmed == true) {
        await state.deleteList(list.id);
        if (_listId == list.id) setState(() => _listId = null);
      }
    }
  }

  /// Adding from a smart list creates an unassigned task that also carries the
  /// smart list's flag, so it is visible in both places:
  ///   - My Day      -> myDay = true,  shown in My Day and Tasks
  ///   - Important   -> isImportant = true, shown in Important and Tasks
  ///   - Planned     -> dueAt = today, shown in Planned and Tasks
  ///   - Tasks       -> plain unassigned task
  /// Adding from a custom list simply targets that list.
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
      presetDueAt: smart == SmartList.planned
          ? DateTime(now.year, now.month, now.day, 9)
          : null,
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
