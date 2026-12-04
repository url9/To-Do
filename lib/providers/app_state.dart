import 'package:flutter/material.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';
import 'package:uuid/uuid.dart';

/// Built-in smart lists that filter tasks across all user lists.
///
/// [tasks] holds unassigned tasks (tasks that do not belong to any custom
/// list). Smart lists are views, not storage: a task added from a smart list
/// always lands in the unassigned [tasks] bucket with the matching flag.
enum SmartList { myDay, important, planned, tasks }

/// Single source of truth for tasks, lists, preferences and plugin state.
class AppState extends ChangeNotifier {
  AppState({StorageService? storage, PluginManager? pluginManager})
      : _storage = storage ?? StorageService(),
        _pluginManager = pluginManager ?? PluginManager();

  final StorageService _storage;
  final PluginManager _pluginManager;
  final Uuid _uuid = const Uuid();

  /// Pre-seeded custom list. It is an ordinary list: it can be deleted.
  static const String inboxListId = 'inbox';

  /// Sentinel for tasks that do not belong to any custom list. These tasks
  /// surface in the "Tasks" smart list.
  static const String unassignedListId = '';

  List<Todo> _todos = <Todo>[];
  List<TodoList> _lists = <TodoList>[];
  List<PluginRecord> _plugins = <PluginRecord>[];
  Map<String, int> _sessions = <String, int>{};
  ThemeMode _themeMode = ThemeMode.system;
  Locale _locale = const Locale('zh');

  // Preferences
  bool _confirmBeforeDelete = true;
  bool _weekStartsOnMonday = true;
  bool _showEmptySmartLists = true;
  bool _notificationsEnabled = true;

  bool _loaded = false;

  List<Todo> get todos => List.unmodifiable(_todos);
  List<TodoList> get lists => List.unmodifiable(_lists);
  List<PluginRecord> get plugins => List.unmodifiable(_plugins);
  List<PluginRecord> get enabledPlugins => _plugins.where((p) => p.enabled).toList();
  ThemeMode get themeMode => _themeMode;
  Locale get locale => _locale;
  bool get loaded => _loaded;

  bool get confirmBeforeDelete => _confirmBeforeDelete;
  bool get weekStartsOnMonday => _weekStartsOnMonday;
  bool get showEmptySmartLists => _showEmptySmartLists;
  bool get notificationsEnabled => _notificationsEnabled;

  List<TodoList> get sortedLists {
    final copy = [..._lists];
    copy.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return copy;
  }

  TodoList? listById(String id) {
    for (final l in _lists) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// Display name for a list id. Unassigned tasks belong to the "Tasks" smart
  /// list, which is localised by callers through [AppLocalizations.smartTasks].
  String listName(String id) => listById(id)?.name ?? id;

  Future<void> load() async {
    // Never let a storage/plugin failure crash startup.
    Map<String, dynamic>? loadedData;
    try {
      loadedData = await _storage.load();
      final data = loadedData;
      if (data != null) {
        _todos = (data['todos'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => Todo.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        _lists = (data['lists'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => TodoList.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        _sessions = Map<String, dynamic>.from(data['sessions'] as Map? ?? const <String, dynamic>{})
            .map((key, value) => MapEntry(key, (value as num?)?.toInt() ?? 0));
        _themeMode = _decodeTheme(data['themeMode'] as String?);
        final language = data['language'] as String? ?? 'zh';
        _locale = Locale(language);

        _confirmBeforeDelete = data['confirmBeforeDelete'] as bool? ?? true;
        _weekStartsOnMonday = data['weekStartsOnMonday'] as bool? ?? true;
        _showEmptySmartLists = data['showEmptySmartLists'] as bool? ?? true;
        _notificationsEnabled = data['notificationsEnabled'] as bool? ?? true;
      }
    } catch (_) {
      // Fall back to empty state if persisted data is corrupt.
    }

    // Seed the Inbox only on first launch. It is an ordinary list: once the
    // user deletes it, it must not silently come back on the next launch.
    if (loadedData == null && !_lists.any((l) => l.id == inboxListId)) {
      _lists = <TodoList>[
        TodoList(id: inboxListId, name: 'Inbox', icon: 'inbox', sortOrder: -1),
        ..._lists,
      ];
    }

    final savedRecords = <PluginRecord>[];
    try {
      final data = await _storage.load();
      savedRecords.addAll((data?['plugins'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => PluginRecord.fromJson(Map<String, dynamic>.from(e))));
    } catch (_) {
      // Ignore malformed saved plugin state.
    }

    List<PluginRecord> installed = const <PluginRecord>[];
    try {
      installed = await _pluginManager.loadInstalled();
    } catch (_) {
      // A plugin store failure must not prevent the app from starting.
    }
    final all = <PluginRecord>[...installed];
    for (final saved in savedRecords) {
      final index = all.indexWhere((p) => p.manifest.id == saved.manifest.id);
      if (index >= 0) {
        all[index] = all[index].copyWith(enabled: saved.enabled);
      }
    }
    _plugins = all;
    _loaded = true;
    notifyListeners();
  }

  ThemeMode _decodeTheme(String? value) => switch (value) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> persist() async {
    await _storage.save(<String, dynamic>{
      'todos': _todos.map((t) => t.toJson()).toList(),
      'lists': _lists.map((l) => l.toJson()).toList(),
      'sessions': _sessions,
      'themeMode': switch (_themeMode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      },
      'language': _locale.languageCode,
      'confirmBeforeDelete': _confirmBeforeDelete,
      'weekStartsOnMonday': _weekStartsOnMonday,
      'showEmptySmartLists': _showEmptySmartLists,
      'notificationsEnabled': _notificationsEnabled,
      'plugins': _plugins.map((p) => p.toJson()).toList(),
    });
  }

  // ---------------------------------------------------------------------------
  // Preferences
  // ---------------------------------------------------------------------------

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    await persist();
  }

  Future<void> setLocale(Locale locale) async {
    _locale = locale;
    notifyListeners();
    await persist();
  }

  Future<void> setConfirmBeforeDelete(bool value) async {
    _confirmBeforeDelete = value;
    notifyListeners();
    await persist();
  }

  Future<void> setWeekStartsOnMonday(bool value) async {
    _weekStartsOnMonday = value;
    notifyListeners();
    await persist();
  }

  Future<void> setShowEmptySmartLists(bool value) async {
    _showEmptySmartLists = value;
    notifyListeners();
    await persist();
  }

  Future<void> setNotificationsEnabled(bool value) async {
    _notificationsEnabled = value;
    notifyListeners();
    await persist();
  }

  // ---------------------------------------------------------------------------
  // Smart lists & list filtering
  // ---------------------------------------------------------------------------

  /// Tasks for a built-in smart list (all smart lists show undone tasks).
  ///
  /// Smart lists are views over the same tasks, not separate buckets. The
  /// "Tasks" list collects unassigned tasks: tasks that belong to no custom
  /// list. A task created from My Day / Important / Planned is still
  /// unassigned, so it shows up both in that smart list and in Tasks.
  List<Todo> todosForSmartList(SmartList list) {
    switch (list) {
      case SmartList.myDay:
        return _todos.where((t) => t.myDay && !t.done).toList()
          ..sort(_defaultSort);
      case SmartList.important:
        return _todos.where((t) => t.isImportant && !t.done).toList()
          ..sort(_defaultSort);
      case SmartList.planned:
        return _todos.where((t) => t.dueAt != null && !t.done).toList()
          ..sort((a, b) => (a.dueAt ?? DateTime.now()).compareTo(b.dueAt ?? DateTime.now()));
      case SmartList.tasks:
        return _todos.where((t) => t.listId.isEmpty && !t.done).toList()
          ..sort(_defaultSort);
    }
  }

  /// Tasks in a user-defined list, including undone and done by default.
  List<Todo> todosForList(String listId) {
    return _todos.where((t) => t.listId == listId).toList()..sort(_defaultSort);
  }

  int countForSmartList(SmartList list) => todosForSmartList(list).length;

  int countForList(String listId) => _todos.where((t) => t.listId == listId && !t.done).length;

  int _defaultSort(Todo a, Todo b) {
    if (a.isImportant != b.isImportant) return a.isImportant ? -1 : 1;
    final priority = b.priority.weight.compareTo(a.priority.weight);
    if (priority != 0) return priority;
    return b.createdAt.compareTo(a.createdAt);
  }

  // ---------------------------------------------------------------------------
  // Lists CRUD
  // ---------------------------------------------------------------------------

  Future<TodoList> addList(String name, {int accent = 0, String icon = 'list'}) async {
    final list = TodoList(
      id: _uuid.v4(),
      name: name.trim(),
      accent: accent,
      icon: icon,
      sortOrder: _lists.length,
      createdAt: DateTime.now(),
    );
    _lists.add(list);
    notifyListeners();
    await persist();
    return list;
  }

  Future<void> renameList(String id, String name) async {
    final index = _lists.indexWhere((l) => l.id == id);
    if (index < 0) return;
    _lists[index] = _lists[index].copyWith(name: name.trim());
    notifyListeners();
    await persist();
  }

  Future<void> updateListAccent(String id, int accent) async {
    final index = _lists.indexWhere((l) => l.id == id);
    if (index < 0) return;
    _lists[index] = _lists[index].copyWith(accent: accent);
    notifyListeners();
    await persist();
  }

  Future<void> deleteList(String id) async {
    // Any list, including the pre-seeded Inbox, can be deleted.
    _lists.removeWhere((l) => l.id == id);
    // Tasks from a deleted list become unassigned and surface in "Tasks"
    // instead of being dumped into Inbox.
    _todos = _todos.map((t) => t.listId == id ? t.copyWith(listId: unassignedListId) : t).toList();
    notifyListeners();
    await persist();
  }

  Future<TodoList?> duplicateList(String id) async {
    final source = listById(id);
    if (source == null) return null;
    final copy = await addList('${source.name} copy', accent: source.accent, icon: source.icon);
    // Copy undone tasks into the new list.
    final copies = _todos
        .where((t) => t.listId == id)
        .map((t) => t.copyWith(id: _uuid.v4(), listId: copy.id, createdAt: DateTime.now()))
        .toList();
    _todos.insertAll(0, copies);
    notifyListeners();
    await persist();
    return copy;
  }

  // ---------------------------------------------------------------------------
  // Tasks
  // ---------------------------------------------------------------------------

  Future<Todo> addTodo({
    required String title,
    String note = '',
    TodoCategory category = TodoCategory.general,
    TodoPriority priority = TodoPriority.normal,
    bool isImportant = false,
    bool myDay = false,
    DateTime? dueAt,
    DateTime? reminderAt,
    RepeatRule repeat = const RepeatRule(),
    List<TodoStep> steps = const <TodoStep>[],
    String listId = unassignedListId,
    int estimatedMinutes = 0,
    String? pluginId,
    Map<String, dynamic> meta = const <String, dynamic>{},
  }) async {
    final todo = Todo(
      id: _uuid.v4(),
      title: title,
      note: note,
      category: category,
      priority: priority,
      isImportant: isImportant,
      myDay: myDay,
      dueAt: dueAt,
      reminderAt: reminderAt,
      repeat: repeat,
      steps: steps,
      listId: listId,
      estimatedMinutes: estimatedMinutes,
      pluginId: pluginId,
      meta: meta,
      createdAt: DateTime.now(),
    );
    _todos.insert(0, todo);
    notifyListeners();
    await persist();
    return todo;
  }

  Future<void> updateTodo(Todo todo) async {
    final index = _todos.indexWhere((t) => t.id == todo.id);
    if (index < 0) return;
    _todos[index] = todo;
    notifyListeners();
    await persist();
  }

  Future<void> deleteTodo(String id) async {
    _todos.removeWhere((t) => t.id == id);
    notifyListeners();
    await persist();
  }

  /// Toggle completion. For recurring tasks, completing spawns the next
  /// occurrence and reschedules instead of leaving the task permanently done.
  Future<void> toggleTodo(String id) async {
    final index = _todos.indexWhere((t) => t.id == id);
    if (index < 0) return;
    final todo = _todos[index];
    // Mark the current task first (its slot stays at [index]), then insert the
    // next occurrence above it so indexes remain correct.
    final now = DateTime.now();
    _todos[index] = todo.copyWith(done: !todo.done, completedAt: todo.done ? null : now);
    if (!todo.done && !todo.repeat.isNone) {
      final base = todo.dueAt ?? DateTime.now();
      final next = todo.repeat.nextAfter(base);
      if (next != null && (todo.repeat.endAt == null || !next.isAfter(todo.repeat.endAt!))) {
        final occurrence = todo.copyWith(
          id: _uuid.v4(),
          dueAt: next,
          reminderAt: todo.reminderAt == null ? null : next,
          done: false,
          completedAt: null,
          createdAt: DateTime.now(),
        );
        _todos.insert(index, occurrence);
      }
    }
    notifyListeners();
    await persist();
  }

  Future<void> toggleImportant(String id) async {
    final index = _todos.indexWhere((t) => t.id == id);
    if (index < 0) return;
    final todo = _todos[index];
    _todos[index] = todo.copyWith(isImportant: !todo.isImportant);
    notifyListeners();
    await persist();
  }

  Future<void> toggleMyDay(String id) async {
    final index = _todos.indexWhere((t) => t.id == id);
    if (index < 0) return;
    final todo = _todos[index];
    _todos[index] = todo.copyWith(myDay: !todo.myDay);
    notifyListeners();
    await persist();
  }

  Future<void> addStep(String todoId, String title) async {
    final index = _todos.indexWhere((t) => t.id == todoId);
    if (index < 0 || title.trim().isEmpty) return;
    final todo = _todos[index];
    final step = TodoStep(id: _uuid.v4(), title: title.trim());
    _todos[index] = todo.copyWith(steps: [...todo.steps, step]);
    notifyListeners();
    await persist();
  }

  Future<void> toggleStep(String todoId, String stepId) async {
    final index = _todos.indexWhere((t) => t.id == todoId);
    if (index < 0) return;
    final todo = _todos[index];
    final steps = todo.steps.map((s) => s.id == stepId ? s.copyWith(done: !s.done) : s).toList();
    _todos[index] = todo.copyWith(steps: steps);
    notifyListeners();
    await persist();
  }

  Future<void> deleteStep(String todoId, String stepId) async {
    final index = _todos.indexWhere((t) => t.id == todoId);
    if (index < 0) return;
    final todo = _todos[index];
    _todos[index] = todo.copyWith(steps: todo.steps.where((s) => s.id != stepId).toList());
    notifyListeners();
    await persist();
  }

  /// Adds focused minutes to a task and to the day's session totals.
  Future<void> logMinutes(String category, int minutes, {String? todoId}) async {
    if (minutes <= 0) return;
    if (todoId != null) {
      final index = _todos.indexWhere((t) => t.id == todoId);
      if (index >= 0) {
        final todo = _todos[index];
        _todos[index] = todo.copyWith(loggedMinutes: todo.loggedMinutes + minutes);
      }
    }
    final key = '${_dateKey(DateTime.now())}|$category';
    _sessions[key] = (_sessions[key] ?? 0) + minutes;
    notifyListeners();
    await persist();
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  /// Minutes logged in the last seven days for a category.
  int weeklyMinutes(String category) {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    var total = 0;
    for (final entry in _sessions.entries) {
      final parts = entry.key.split('|');
      if (parts.length != 2 || parts[1] != category) continue;
      final date = DateTime.tryParse(parts[0]);
      if (date != null && !date.isBefore(cutoff)) total += entry.value;
    }
    for (final todo in _todos) {
      if (!todo.createdAt.isBefore(cutoff)) continue;
      final pluginCategory = todo.pluginCategory;
      final matches = pluginCategory == category ||
          (pluginCategory == null && todo.category.key == category);
      if (matches) total += todo.loggedMinutes;
    }
    return total;
  }

  String categoryKeyOf(Todo todo) => todo.pluginCategory ?? todo.category.key;

  int get streakDays {
    final activeDays = <String>{
      for (final entry in _sessions.entries) if (entry.value > 0) entry.key.split('|').first,
      for (final todo in _todos.where((t) => t.done)) _dateKey(todo.completedAt ?? todo.createdAt),
    };
    var streak = 0;
    var cursor = DateTime.now();
    while (activeDays.contains(_dateKey(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  // ---------------------------------------------------------------------------
  // Plugins
  // ---------------------------------------------------------------------------

  Future<void> togglePlugin(String id) async {
    final index = _plugins.indexWhere((p) => p.manifest.id == id);
    if (index < 0) return;
    final record = _plugins[index];
    _plugins[index] = record.copyWith(enabled: !record.enabled);
    notifyListeners();
    await persist();
  }

  Future<void> installPlugin(PluginRecord record) async {
    _plugins.removeWhere((p) => p.manifest.id == record.manifest.id);
    _plugins.add(record);
    notifyListeners();
    await persist();
  }

  Future<void> uninstallPlugin(PluginRecord record) async {
    await _pluginManager.remove(record);
    _plugins.removeWhere((p) => p.manifest.id == record.manifest.id && p.source == 'installed');
    notifyListeners();
    await persist();
  }

  PluginManager get pluginManager => _pluginManager;

  // ---------------------------------------------------------------------------
  // Data import / export
  // ---------------------------------------------------------------------------

  Future<String?> exportData() => _storage.exportData();

  Future<Map<String, dynamic>?> importData() => _storage.importData();

  Future<void> replaceData(Map<String, dynamic> data) async {
    _todos = (data['todos'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Todo.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    _lists = (data['lists'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => TodoList.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    // Import restores lists verbatim. Inbox is not force-injected: it may have
    // been legitimately deleted. Ensure at least the core lists exist.
    final language = data['language'] as String? ?? 'zh';
    _locale = Locale(language);
    await persist();
    notifyListeners();
  }

  Future<void> clearAll() async {
    _todos.clear();
    _sessions.clear();
    await persist();
    notifyListeners();
  }
}
