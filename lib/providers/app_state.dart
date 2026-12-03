import 'package:flutter/material.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';
import 'package:uuid/uuid.dart';

/// Single source of truth for tasks, preferences and plugin state.
class AppState extends ChangeNotifier {
  AppState({StorageService? storage, PluginManager? pluginManager})
      : _storage = storage ?? StorageService(),
        _pluginManager = pluginManager ?? PluginManager();

  final StorageService _storage;
  final PluginManager _pluginManager;
  final Uuid _uuid = const Uuid();

  List<Todo> _todos = <Todo>[];
  List<PluginRecord> _plugins = <PluginRecord>[];
  Map<String, int> _sessions = <String, int>{};
  ThemeMode _themeMode = ThemeMode.system;
  Locale _locale = const Locale('zh');
  bool _loaded = false;

  List<Todo> get todos => List.unmodifiable(_todos);
  List<PluginRecord> get plugins => List.unmodifiable(_plugins);
  List<PluginRecord> get enabledPlugins => _plugins.where((p) => p.enabled).toList();
  ThemeMode get themeMode => _themeMode;
  Locale get locale => _locale;
  bool get loaded => _loaded;

  Future<void> load() async {
    // Never let a storage/plugin failure crash startup.
    try {
      final data = await _storage.load();
      if (data != null) {
        _todos = (data['todos'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => Todo.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        _sessions = Map<String, dynamic>.from(data['sessions'] as Map? ?? const <String, dynamic>{})
            .map((key, value) => MapEntry(key, (value as num?)?.toInt() ?? 0));
        _themeMode = _decodeTheme(data['themeMode'] as String?);
        final language = data['language'] as String? ?? 'zh';
        _locale = Locale(language);
      }
    } catch (_) {
      // Fall back to empty state if persisted data is corrupt.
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
      'sessions': _sessions,
      'themeMode': switch (_themeMode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      },
      'language': _locale.languageCode,
      'plugins': _plugins.map((p) => p.toJson()).toList(),
    });
  }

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

  Future<Todo> addTodo({
    required String title,
    String note = '',
    TodoCategory category = TodoCategory.general,
    TodoPriority priority = TodoPriority.normal,
    DateTime? dueAt,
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
      dueAt: dueAt,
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

  Future<void> toggleTodo(String id) async {
    final index = _todos.indexWhere((t) => t.id == id);
    if (index < 0) return;
    final todo = _todos[index];
    _todos[index] = todo.copyWith(done: !todo.done);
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
  ///
  /// A plugin category matches both the plugin-owned key carried by a task and
  /// the core category, so plugin goals advance when time is logged on tasks
  /// the plugin created.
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

  /// The category key a task contributes to: the plugin-owned key when the
  /// task came from a plugin, otherwise the core category.
  String categoryKeyOf(Todo todo) => todo.pluginCategory ?? todo.category.key;

  int get streakDays {
    final activeDays = <String>{
      for (final entry in _sessions.entries) if (entry.value > 0) entry.key.split('|').first,
      for (final todo in _todos.where((t) => t.done)) _dateKey(todo.createdAt),
    };
    var streak = 0;
    var cursor = DateTime.now();
    while (activeDays.contains(_dateKey(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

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

  Future<String?> exportData() => _storage.exportData();

  Future<Map<String, dynamic>?> importData() => _storage.importData();

  Future<void> replaceData(Map<String, dynamic> data) async {
    _todos = (data['todos'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Todo.fromJson(Map<String, dynamic>.from(e)))
        .toList();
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
