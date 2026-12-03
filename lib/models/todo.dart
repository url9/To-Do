/// The core todo list has a single neutral category. Plugins may attach their
/// own category key via [Todo.pluginId] / [Todo.meta] without the core app
/// hard-coding any domain-specific categories.
enum TodoCategory { general }

extension TodoCategoryX on TodoCategory {
  String get key => 'general';

  static TodoCategory fromKey(String? key) => TodoCategory.general;
}

/// Priority levels, kept intentionally simple.
enum TodoPriority { low, normal, high }

extension TodoPriorityX on TodoPriority {
  int get weight => switch (this) {
        TodoPriority.low => 0,
        TodoPriority.normal => 1,
        TodoPriority.high => 2,
      };

  static TodoPriority fromWeight(int? weight) => switch (weight) {
        2 => TodoPriority.high,
        0 => TodoPriority.low,
        _ => TodoPriority.normal,
      };
}

/// A single todo item.
///
/// [loggedMinutes] is accumulated by the time logger; [pluginId] links a task
/// back to the plugin whose quick action created it.
class Todo {
  const Todo({
    required this.id,
    required this.title,
    required this.createdAt,
    this.note = '',
    this.category = TodoCategory.general,
    this.priority = TodoPriority.normal,
    this.done = false,
    this.dueAt,
    this.estimatedMinutes = 0,
    this.loggedMinutes = 0,
    this.pluginId,
    this.meta = const <String, dynamic>{},
  });

  final String id;
  final String title;
  final String note;
  final TodoCategory category;
  final TodoPriority priority;
  final bool done;
  final DateTime createdAt;
  final DateTime? dueAt;
  final int estimatedMinutes;
  final int loggedMinutes;
  final String? pluginId;
  final Map<String, dynamic> meta;

  /// The plugin-owned category key, when this task was created by a plugin
  /// quick action. The core app has a single neutral category, so the key is
  /// carried in [meta] to keep progress tied to the plugin that owns it.
  String? get pluginCategory {
    final value = meta['pluginCategory'];
    return value is String && value.isNotEmpty ? value : null;
  }

  bool get isToday {
    final now = DateTime.now();
    final due = dueAt;
    if (due == null) return createdAt.day == now.day && createdAt.month == now.month && createdAt.year == now.year;
    return due.day == now.day && due.month == now.month && due.year == now.year;
  }

  Todo copyWith({
    String? id,
    String? title,
    String? note,
    TodoCategory? category,
    TodoPriority? priority,
    bool? done,
    DateTime? createdAt,
    DateTime? dueAt,
    bool clearDueAt = false,
    int? estimatedMinutes,
    int? loggedMinutes,
    String? pluginId,
    bool clearPluginId = false,
    Map<String, dynamic>? meta,
  }) {
    return Todo(
      id: id ?? this.id,
      title: title ?? this.title,
      note: note ?? this.note,
      category: category ?? this.category,
      priority: priority ?? this.priority,
      done: done ?? this.done,
      createdAt: createdAt ?? this.createdAt,
      dueAt: clearDueAt ? null : (dueAt ?? this.dueAt),
      estimatedMinutes: estimatedMinutes ?? this.estimatedMinutes,
      loggedMinutes: loggedMinutes ?? this.loggedMinutes,
      pluginId: clearPluginId ? null : (pluginId ?? this.pluginId),
      meta: meta ?? this.meta,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'note': note,
        'category': category.key,
        'priority': priority.weight,
        'done': done,
        'createdAt': createdAt.toIso8601String(),
        'dueAt': dueAt?.toIso8601String(),
        'estimatedMinutes': estimatedMinutes,
        'loggedMinutes': loggedMinutes,
        'pluginId': pluginId,
        'meta': meta,
      };

  factory Todo.fromJson(Map<String, dynamic> json) => Todo(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        note: json['note'] as String? ?? '',
        category: TodoCategoryX.fromKey(json['category'] as String?),
        priority: TodoPriorityX.fromWeight((json['priority'] as num?)?.toInt()),
        done: json['done'] as bool? ?? false,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
        dueAt: json['dueAt'] == null ? null : DateTime.tryParse(json['dueAt'] as String),
        estimatedMinutes: (json['estimatedMinutes'] as num?)?.toInt() ?? 0,
        loggedMinutes: (json['loggedMinutes'] as num?)?.toInt() ?? 0,
        pluginId: json['pluginId'] as String?,
        meta: Map<String, dynamic>.from(json['meta'] as Map? ?? const <String, dynamic>{}),
      );
}
