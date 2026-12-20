// Generic, domain-free card content contributed by a plugin.
//
// The host renders only the generic shell (title, metrics, a progress ring,
// a trend line, a heat calendar and action buttons). Every label and value
// comes from the plugin handler, so the host never knows a business term:
// vocabulary, trends or habits are all expressed with the same building
// blocks. This file contains only parsing; rendering lives in
// widgets/plugin_card_body.dart.

/// Default thresholds for the four-level heat calendar. A plugin may override
/// them per card with `calendar.heatLevels`; absent values fall back to this
/// host constant instead of business-specific hardcoded numbers.
const List<num> kDefaultHeatLevels = <num>[30, 60, 120];

/// Layout identifiers for the generic calendar block. `strip` is the compact
/// heat strip (the historical default); `month` is a full month grid. These are
/// presentation modes only — neither carries a business meaning.
const String kCalendarLayoutStrip = 'strip';
const String kCalendarLayoutMonth = 'month';

/// One labelled value in a card, e.g. `{ label: 'Due today', value: 12 }`.
class PluginCardMetric {
  const PluginCardMetric({
    required this.label,
    required this.value,
    this.icon = '',
  });

  final String label;
  final String value;
  final String icon;

  static PluginCardMetric? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final label = map['label'] as String?;
    if (label == null || label.isEmpty) return null;
    final value = map['value'];
    return PluginCardMetric(
      label: label,
      value: value == null ? '' : '$value',
      icon: map['icon'] as String? ?? '',
    );
  }
}

/// A generic progress ring. `value`/`total` come straight from the plugin.
class PluginCardProgress {
  const PluginCardProgress({
    required this.value,
    required this.total,
    this.label = '',
  });

  final num value;
  final num total;
  final String label;

  static PluginCardProgress? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final value = map['value'];
    final total = map['total'];
    if (value is! num || total is! num) return null;
    return PluginCardProgress(
      value: value,
      total: total,
      label: map['label'] as String? ?? '',
    );
  }
}

/// A minimal trend line. Points are unitless numbers; the host draws a
/// single-colour polyline and never attaches meaning to the series.
class PluginCardChart {
  const PluginCardChart({
    required this.points,
    this.labels = const <String>[],
    this.label = '',
  });

  final List<num> points;
  final List<String> labels;
  final String label;

  static PluginCardChart? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final points = (map['points'] as List? ?? const <dynamic>[])
        .whereType<num>()
        .toList();
    if (points.isEmpty) return null;
    final labels = (map['labels'] as List? ?? const <dynamic>[])
        .map((e) => e == null ? '' : '$e')
        .toList();
    return PluginCardChart(
      points: points,
      labels: labels,
      label: map['label'] as String? ?? '',
    );
  }
}

/// One day cell of a generic heat calendar.
///
/// [date] is optional: in month layout it positions the cell on the grid
/// (`YYYY-MM-DD`); in strip layout it is unused. Cells without a date still
/// render in strip layout and fill the month grid in order when it is present.
class PluginCardCalendarDay {
  const PluginCardCalendarDay({
    this.date = '',
    required this.value,
    this.today = false,
    this.future = false,
  });

  final String date;
  final num value;
  final bool today;
  final bool future;

  static PluginCardCalendarDay? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final date = map['date'] as String? ?? '';
    final hasValue = map['value'] is num;
    // A cell is useful if it has a date (month layout) or a value (strip
    // layout). Requiring at least one keeps old value-only cells valid.
    if (date.isEmpty && !hasValue) return null;
    return PluginCardCalendarDay(
      date: date,
      value: hasValue ? map['value'] as num : 0,
      today: map['today'] as bool? ?? false,
      future: map['future'] as bool? ?? false,
    );
  }
}

/// A generic calendar. [layout] selects the presentation: [kCalendarLayoutStrip]
/// (default, compact heat strip) or [kCalendarLayoutMonth] (month grid with day
/// numbers). Heat levels are configurable and fall back to [kDefaultHeatLevels].
class PluginCardCalendar {
  const PluginCardCalendar({
    required this.days,
    this.heatLevels = kDefaultHeatLevels,
    this.month = '',
    this.achieved,
    this.tracked,
    this.layout = kCalendarLayoutStrip,
  });

  final List<PluginCardCalendarDay> days;
  final List<num> heatLevels;
  final String month;
  final int? achieved;
  final int? tracked;
  final String layout;

  bool get isMonth => layout == kCalendarLayoutMonth;

  /// Maps a day value onto one of four levels (0 = empty, 3 = hottest).
  int levelOf(num value) {
    if (value <= 0) return 0;
    final levels = heatLevels.isEmpty ? kDefaultHeatLevels : heatLevels;
    var level = 1;
    for (final threshold in levels) {
      if (value >= threshold) level++;
    }
    return level > 3 ? 3 : level;
  }

  static PluginCardCalendar? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final days = (map['days'] as List? ?? const <dynamic>[])
        .map(PluginCardCalendarDay.fromJson)
        .whereType<PluginCardCalendarDay>()
        .toList();
    if (days.isEmpty) return null;
    final rawLevels = (map['heatLevels'] as List? ?? const <dynamic>[])
        .whereType<num>()
        .toList();
    return PluginCardCalendar(
      days: days,
      heatLevels: rawLevels.isEmpty ? kDefaultHeatLevels : rawLevels,
      month: map['month'] as String? ?? '',
      achieved: (map['achieved'] as num?)?.toInt(),
      tracked: (map['tracked'] as num?)?.toInt(),
      layout: map['layout'] as String? ?? kCalendarLayoutStrip,
    );
  }
}

/// Progress of one badge toward being unlocked. All fields are optional so a
/// plugin may omit the whole block; the host only draws value/total and the
/// plugin-supplied [label] and never interprets the metric.
class PluginCardBadgeProgress {
  const PluginCardBadgeProgress({
    this.value,
    this.total,
    this.label = '',
  });

  final num? value;
  final num? total;
  final String label;

  static PluginCardBadgeProgress? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    return PluginCardBadgeProgress(
      value: map['value'] is num ? map['value'] as num : null,
      total: map['total'] is num ? map['total'] as num : null,
      label: map['label'] as String? ?? '',
    );
  }
}

/// One badge tile. The host attaches no meaning to the id or title: it simply
/// shows [image] (or [icon] as a fallback) and a small caption. [unlocked] and
/// [unlockedAt] are opaque display state supplied by the plugin.
class PluginCardBadge {
  const PluginCardBadge({
    required this.id,
    this.title = '',
    this.desc = '',
    this.image = '',
    this.icon = '',
    this.unlocked = false,
    this.unlockedAt,
    this.progress,
  });

  final String id;
  final String title;
  final String desc;
  final String image;
  final String icon;
  final bool unlocked;
  final String? unlockedAt;
  final PluginCardBadgeProgress? progress;

  static PluginCardBadge? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = map['id'] as String?;
    if (id == null || id.isEmpty) return null;
    return PluginCardBadge(
      id: id,
      title: map['title'] as String? ?? '',
      desc: map['desc'] as String? ?? '',
      image: map['image'] as String? ?? '',
      icon: map['icon'] as String? ?? '',
      unlocked: map['unlocked'] as bool? ?? false,
      unlockedAt: map['unlockedAt'] as String?,
      progress: PluginCardBadgeProgress.fromJson(map['progress']),
    );
  }
}

/// A named group of badges. [title] and grouping are entirely plugin-owned.
class PluginCardBadgeGroup {
  const PluginCardBadgeGroup({
    this.title = '',
    this.badges = const <PluginCardBadge>[],
  });

  final String title;
  final List<PluginCardBadge> badges;

  static PluginCardBadgeGroup? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final badges = (map['badges'] as List? ?? const <dynamic>[])
        .map(PluginCardBadge.fromJson)
        .whereType<PluginCardBadge>()
        .toList();
    return PluginCardBadgeGroup(
      title: map['title'] as String? ?? '',
      badges: badges,
    );
  }
}

/// A generic badge/gallery block: a count plus grouped tiles. The host knows
/// nothing about what a badge means — the plugin supplies every label, image
/// and state. Absent from the payload, this block is not rendered at all.
class PluginCardBadges {
  const PluginCardBadges({
    this.title,
    this.unlockedCount = 0,
    this.groups = const <PluginCardBadgeGroup>[],
  });

  /// Optional header, e.g. "我的勋章". When null the host uses its own l10n
  /// default; a plugin may override it to any string.
  final String? title;
  final int unlockedCount;
  final List<PluginCardBadgeGroup> groups;

  static PluginCardBadges? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final groups = (map['groups'] as List? ?? const <dynamic>[])
        .map(PluginCardBadgeGroup.fromJson)
        .whereType<PluginCardBadgeGroup>()
        .toList();
    return PluginCardBadges(
      title: map['title'] as String?,
      unlockedCount: (map['unlockedCount'] as num?)?.toInt() ?? 0,
      groups: groups,
    );
  }
}

/// A declarative form request. The host invokes [getHandler] to obtain the
/// form definition, shows the generic form sheet, then invokes [saveHandler]
/// with the collected values. The host never interprets the field semantics.
class PluginOpenForm {
  const PluginOpenForm({
    required this.getHandler,
    required this.saveHandler,
    this.basePayload = const <String, dynamic>{},
  });

  final String getHandler;
  final String saveHandler;
  final Map<String, dynamic> basePayload;

  /// Parses an `openForm` block. Returns null unless both handlers are present,
  /// so an empty/partial block never pops a form.
  static PluginOpenForm? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final getHandler = map['getHandler'] as String?;
    final saveHandler = map['saveHandler'] as String?;
    if (getHandler == null ||
        getHandler.isEmpty ||
        saveHandler == null ||
        saveHandler.isEmpty) {
      return null;
    }
    return PluginOpenForm(
      getHandler: getHandler,
      saveHandler: saveHandler,
      basePayload: map['basePayload'] is Map
          ? Map<String, dynamic>.from(map['basePayload'] as Map)
          : <String, dynamic>{},
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'getHandler': getHandler,
        'saveHandler': saveHandler,
        'basePayload': basePayload,
      };
}

/// A generic action button. It either declares an [openForm] inline or names a
/// [handler] whose result may itself contain an `openForm` block. Both paths
/// are host-generic and never carry a fixed business meaning.
class PluginCardAction {
  const PluginCardAction({
    required this.id,
    required this.label,
    this.icon = 'bolt',
    this.handler = '',
    this.payload = const <String, dynamic>{},
    this.openForm,
  });

  final String id;
  final String label;
  final String icon;
  final String handler;
  final Map<String, dynamic> payload;
  final PluginOpenForm? openForm;

  static PluginCardAction? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final label = map['label'] as String?;
    if (label == null || label.isEmpty) return null;
    return PluginCardAction(
      id: map['id'] as String? ?? '',
      label: label,
      icon: map['icon'] as String? ?? 'bolt',
      handler: map['handler'] as String? ?? '',
      payload: map['payload'] is Map
          ? Map<String, dynamic>.from(map['payload'] as Map)
          : <String, dynamic>{},
      openForm: PluginOpenForm.fromJson(map['openForm']),
    );
  }
}

/// The full generic card payload returned by a plugin handler.
///
/// Text fields are supplied by the plugin (already localized by the plugin's
/// own logic, like timeline categories), so the host never hard-codes a
/// user-facing label. Legacy `{ done, total, streakDays }` cards are rendered
/// by the home screen with `AppLocalizations` and do not use this parser.
class PluginCardPayload {
  const PluginCardPayload({
    this.title,
    this.subtitle,
    this.anchor,
    this.metrics = const <PluginCardMetric>[],
    this.progress,
    this.chart,
    this.calendar,
    this.badges,
    this.actions = const <PluginCardAction>[],
    this.openForm,
  });

  final String? title;
  final String? subtitle;

  /// Optional section anchor id. A tab sidebar item with `target` equal to this
  /// value scrolls to this card. Purely a navigation handle — no business
  /// meaning is attached by the host.
  final String? anchor;
  final List<PluginCardMetric> metrics;
  final PluginCardProgress? progress;
  final PluginCardChart? chart;
  final PluginCardCalendar? calendar;
  final PluginCardBadges? badges;
  final List<PluginCardAction> actions;
  final PluginOpenForm? openForm;

  bool get isEmpty =>
      title == null &&
      subtitle == null &&
      metrics.isEmpty &&
      progress == null &&
      chart == null &&
      calendar == null &&
      badges == null &&
      actions.isEmpty &&
      openForm == null;

  factory PluginCardPayload.fromJson(Map<String, dynamic> json) {
    final metrics = (json['metrics'] as List? ?? const <dynamic>[])
        .map(PluginCardMetric.fromJson)
        .whereType<PluginCardMetric>()
        .toList();
    final actions = (json['actions'] as List? ?? const <dynamic>[])
        .map(PluginCardAction.fromJson)
        .whereType<PluginCardAction>()
        .toList();
    return PluginCardPayload(
      title: json['title'] as String?,
      subtitle: json['subtitle'] as String?,
      anchor: json['anchor'] as String?,
      metrics: metrics,
      progress: PluginCardProgress.fromJson(json['progress']),
      chart: PluginCardChart.fromJson(json['chart']),
      calendar: PluginCardCalendar.fromJson(json['calendar']),
      badges: PluginCardBadges.fromJson(json['badges']),
      actions: actions,
      openForm: PluginOpenForm.fromJson(json['openForm']),
    );
  }

  /// True when the handler returned at least one generic section. Host callers
  /// use this to choose the generic renderer over a legacy, l10n-backed card.
  bool get hasGenericContent =>
      progress != null ||
      chart != null ||
      calendar != null ||
      badges != null ||
      metrics.isNotEmpty ||
      actions.isNotEmpty ||
      openForm != null;
}
