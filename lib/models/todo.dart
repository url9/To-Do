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

/// How a completed recurring task reappears.
enum RepeatFrequency { none, daily, weekly, monthly, yearly, weekdays, custom }

extension RepeatFrequencyX on RepeatFrequency {
  String get key => switch (this) {
        RepeatFrequency.none => 'none',
        RepeatFrequency.daily => 'daily',
        RepeatFrequency.weekly => 'weekly',
        RepeatFrequency.monthly => 'monthly',
        RepeatFrequency.yearly => 'yearly',
        RepeatFrequency.weekdays => 'weekdays',
        RepeatFrequency.custom => 'custom',
      };

  static RepeatFrequency fromKey(String? key) => switch (key) {
        'daily' => RepeatFrequency.daily,
        'weekly' => RepeatFrequency.weekly,
        'monthly' => RepeatFrequency.monthly,
        'yearly' => RepeatFrequency.yearly,
        'weekdays' => RepeatFrequency.weekdays,
        'custom' => RepeatFrequency.custom,
        _ => RepeatFrequency.none,
      };
}

/// A recurrence rule. [interval] is the number of periods between repeats;
/// [weekdays] uses DateTime.weekday (1 = Monday … 7 = Sunday) for weekly/custom.
class RepeatRule {
  const RepeatRule({
    this.frequency = RepeatFrequency.none,
    this.interval = 1,
    this.weekdays = const <int>{},
    this.endAt,
  });

  final RepeatFrequency frequency;
  final int interval;
  final Set<int> weekdays;
  final DateTime? endAt;

  bool get isNone => frequency == RepeatFrequency.none;

  RepeatRule copyWith({
    RepeatFrequency? frequency,
    int? interval,
    Set<int>? weekdays,
    DateTime? endAt,
    bool clearEndAt = false,
  }) =>
      RepeatRule(
        frequency: frequency ?? this.frequency,
        interval: interval ?? this.interval,
        weekdays: weekdays ?? this.weekdays,
        endAt: clearEndAt ? null : (endAt ?? this.endAt),
      );

  /// Returns the next due date after [from], or null for no recurrence.
  DateTime? nextAfter(DateTime from) {
    var step = interval < 1 ? 1 : interval;
    switch (frequency) {
      case RepeatFrequency.none:
        return null;
      case RepeatFrequency.daily:
        return from.add(Duration(days: step));
      case RepeatFrequency.weekdays:
        var next = from.add(const Duration(days: 1));
        while (next.weekday == 6 || next.weekday == 7) {
          next = next.add(const Duration(days: 1));
        }
        return next;
      case RepeatFrequency.weekly:
        return from.add(Duration(days: 7 * step));
      case RepeatFrequency.monthly:
        return DateTime(from.year, from.month + step, from.day, from.hour, from.minute);
      case RepeatFrequency.yearly:
        return DateTime(from.year + step, from.month, from.day, from.hour, from.minute);
      case RepeatFrequency.custom:
        if (weekdays.isEmpty) return from.add(Duration(days: 7 * step));
        final sorted = weekdays.toList()..sort();
        for (final w in sorted) {
          var diff = w - from.weekday;
          if (diff <= 0) diff += 7;
          final candidate = DateTime(from.year, from.month, from.day + diff, from.hour, from.minute);
          if (candidate.isAfter(from)) return candidate;
        }
        return from.add(const Duration(days: 7));
    }
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'frequency': frequency.key,
        'interval': interval,
        'weekdays': weekdays.toList()..sort(),
        'endAt': endAt?.toIso8601String(),
      };

  factory RepeatRule.fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return const RepeatRule();
    return RepeatRule(
      frequency: RepeatFrequencyX.fromKey(json['frequency'] as String?),
      interval: (json['interval'] as num?)?.toInt() ?? 1,
      weekdays: (json['weekdays'] as List?)
              ?.whereType<num>()
              .map((e) => e.toInt())
              .toSet() ??
          const <int>{},
      endAt: json['endAt'] == null ? null : DateTime.tryParse(json['endAt'] as String),
    );
  }
}

/// A subtask step within a todo.
class TodoStep {
  const TodoStep({required this.id, required this.title, this.done = false});

  final String id;
  final String title;
  final bool done;

  TodoStep copyWith({String? title, bool? done}) => TodoStep(
        id: id,
        title: title ?? this.title,
        done: done ?? this.done,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{'id': id, 'title': title, 'done': done};

  factory TodoStep.fromJson(Map<String, dynamic> json) => TodoStep(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        done: json['done'] as bool? ?? false,
      );
}

/// A user-defined list. Lists are monochrome; [accent] is a grayscale/pattern
/// index used only to visually distinguish lists while keeping the app black & white.
class TodoList {
  const TodoList({
    required this.id,
    required this.name,
    this.accent = 0,
    this.icon = 'list',
    this.sortOrder = 0,
    this.createdAt,
  });

  final String id;
  final String name;
  final int accent;
  final String icon;
  final int sortOrder;
  final DateTime? createdAt;

  TodoList copyWith({
    String? name,
    int? accent,
    String? icon,
    int? sortOrder,
  }) =>
      TodoList(
        id: id,
        name: name ?? this.name,
        accent: accent ?? this.accent,
        icon: icon ?? this.icon,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'accent': accent,
        'icon': icon,
        'sortOrder': sortOrder,
        'createdAt': createdAt?.toIso8601String(),
      };

  factory TodoList.fromJson(Map<String, dynamic> json) => TodoList(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        accent: (json['accent'] as num?)?.toInt() ?? 0,
        icon: json['icon'] as String? ?? 'list',
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
        createdAt: json['createdAt'] == null ? null : DateTime.tryParse(json['createdAt'] as String),
      );
}

/// A single todo item.
///
/// [loggedMinutes] is accumulated by the time logger; [pluginId] links a task
/// back to the plugin whose quick action created it. [listId] groups a task
/// into a user-defined list (defaults to the inbox list).
class Todo {
  const Todo({
    required this.id,
    required this.title,
    required this.createdAt,
    this.note = '',
    this.category = TodoCategory.general,
    this.priority = TodoPriority.normal,
    this.done = false,
    this.isImportant = false,
    this.myDay = false,
    this.dueAt,
    this.reminderAt,
    this.repeat = const RepeatRule(),
    this.steps = const <TodoStep>[],
    this.listId = 'inbox',
    this.completedAt,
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
  final bool isImportant;
  final bool myDay;
  final DateTime createdAt;
  final DateTime? dueAt;
  final DateTime? reminderAt;
  final RepeatRule repeat;
  final List<TodoStep> steps;
  final String listId;
  final DateTime? completedAt;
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

  int get doneSteps => steps.where((s) => s.done).length;

  bool get isToday {
    final now = DateTime.now();
    final due = dueAt;
    if (due == null) {
      return createdAt.day == now.day && createdAt.month == now.month && createdAt.year == now.year;
    }
    return due.day == now.day && due.month == now.month && due.year == now.year;
  }

  /// True when the task is due strictly before today (overdue).
  bool get isOverdue {
    final due = dueAt;
    if (due == null || done) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return DateTime(due.year, due.month, due.day).isBefore(today);
  }

  Todo copyWith({
    String? id,
    String? title,
    String? note,
    TodoCategory? category,
    TodoPriority? priority,
    bool? done,
    bool? isImportant,
    bool? myDay,
    DateTime? createdAt,
    DateTime? dueAt,
    bool clearDueAt = false,
    DateTime? reminderAt,
    bool clearReminderAt = false,
    RepeatRule? repeat,
    List<TodoStep>? steps,
    String? listId,
    DateTime? completedAt,
    bool clearCompletedAt = false,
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
      isImportant: isImportant ?? this.isImportant,
      myDay: myDay ?? this.myDay,
      createdAt: createdAt ?? this.createdAt,
      dueAt: clearDueAt ? null : (dueAt ?? this.dueAt),
      reminderAt: clearReminderAt ? null : (reminderAt ?? this.reminderAt),
      repeat: repeat ?? this.repeat,
      steps: steps ?? this.steps,
      listId: listId ?? this.listId,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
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
        'isImportant': isImportant,
        'myDay': myDay,
        'createdAt': createdAt.toIso8601String(),
        'dueAt': dueAt?.toIso8601String(),
        'reminderAt': reminderAt?.toIso8601String(),
        'repeat': repeat.toJson(),
        'steps': steps.map((s) => s.toJson()).toList(),
        'listId': listId,
        'completedAt': completedAt?.toIso8601String(),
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
        isImportant: json['isImportant'] as bool? ?? false,
        myDay: json['myDay'] as bool? ?? false,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
        dueAt: json['dueAt'] == null ? null : DateTime.tryParse(json['dueAt'] as String),
        reminderAt: json['reminderAt'] == null ? null : DateTime.tryParse(json['reminderAt'] as String),
        repeat: RepeatRule.fromJson(
          json['repeat'] == null ? null : Map<String, dynamic>.from(json['repeat'] as Map),
        ),
        steps: (json['steps'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => TodoStep.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        listId: json['listId'] as String? ?? 'inbox',
        completedAt: json['completedAt'] == null ? null : DateTime.tryParse(json['completedAt'] as String),
        estimatedMinutes: (json['estimatedMinutes'] as num?)?.toInt() ?? 0,
        loggedMinutes: (json['loggedMinutes'] as num?)?.toInt() ?? 0,
        pluginId: json['pluginId'] as String?,
        meta: Map<String, dynamic>.from(json['meta'] as Map? ?? const <String, dynamic>{}),
      );
}
