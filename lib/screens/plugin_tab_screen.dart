import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/models/plugin_card.dart';
import 'package:todo/models/plugin_grid.dart';
import 'package:todo/models/plugin_tab_sidebar.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/plugin_card_body.dart';
import 'package:todo/widgets/plugin_form_launcher.dart';
import 'package:todo/widgets/plugin_form_sheet.dart';
import 'package:todo/widgets/plugin_grid_section.dart';
import 'package:todo/widgets/plugin_icons.dart';
import 'package:todo/widgets/plugin_invoke.dart';
import 'package:todo/widgets/section_header.dart';
import 'package:todo/widgets/todo_editor_sheet.dart';

/// Renders a tab contributed by an installed plugin.
///
/// Two rendering paths:
///  - when the plugin contributes `tab.handler`, the tab shows live content:
///    a compact two-column goal grid (minutes, task completion, a 7-day
///    activity strip and a streak badge), today's time-line (what was done
///    between which hours, add/delete supported through the plugin's span
///    handlers) and an achievement month calendar. All numbers come from the
///    plugin handler through the bridge.
///  - otherwise the tab falls back to the manifest goals rendered as
///    full-width cards, exactly like earlier versions.
class PluginTabScreen extends StatefulWidget {
  const PluginTabScreen({super.key, required this.tab});

  final PluginTab tab;

  @override
  State<PluginTabScreen> createState() => _PluginTabScreenState();
}

class _PluginTabScreenState extends State<PluginTabScreen> {
  /// Sidebar declared by the tabView handler. _TabContent publishes it after
  /// each load; the title-level menu button and the drawer both read it.
  PluginTabSidebar _sidebar = const PluginTabSidebar();

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// Anchor registry shared with _TabContent. Each rendered section/card puts
  /// its GlobalKey here under a stable id; a sidebar row scrolls to that anchor.
  final Map<String, GlobalKey> _anchors = <String, GlobalKey>{};

  GlobalKey anchorFor(String id) =>
      _anchors.putIfAbsent(id, () => GlobalKey(debugLabel: 'tab-anchor:$id'));

  void publishSidebar(PluginTabSidebar sidebar) {
    if (sidebar == _sidebar) return;
    // Defer: setState mid-build (from _TabContent's builder) is not allowed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _sidebar = sidebar);
    });
  }

  void scrollToAnchor(String target) {
    final anchorContext = _anchors[target]?.currentContext;
    _scaffoldKey.currentState?.closeDrawer();
    if (anchorContext == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        anchorContext,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: 0.05,
      );
    });
  }

  void _openDrawer() => _scaffoldKey.currentState?.openDrawer();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = context.watch<AppState>();
    final locale = l10n.localeName;

    final plugin = state.enabledPlugins
        .where((p) => p.manifest.id == widget.tab.pluginId)
        .toList();
    final goals = <PluginGoal>[
      for (final record in plugin) ...record.manifest.goals,
    ];

    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        leading: _sidebar.isEmpty
            ? null
            : IconButton(
                tooltip: l10n.tabSidebarOpen,
                icon: Icon(pluginIcon(_sidebar.menuIcon)),
                onPressed: _openDrawer,
              ),
        title: Text(widget.tab.title.get(locale)),
      ),
      drawer: _sidebar.isEmpty
          ? null
          : _TabSidebarDrawer(
              sidebar: _sidebar,
              title: widget.tab.title.get(locale),
              locale: locale,
              onNavigate: scrollToAnchor,
            ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          children: [
            if (goals.isEmpty)
              _emptyGoals(l10n, Theme.of(context).colorScheme)
            else if (plugin.isNotEmpty && plugin.first.manifest.tabHandler != null)
              _TabContent(
                record: plugin.first,
                handler: plugin.first.manifest.tabHandler!,
                goals: goals,
                onSidebar: publishSidebar,
                anchorFor: anchorFor,
              )
            else ...[
              SectionHeader(title: l10n.weeklyGoal),
              ...goals.map(
                (goal) => _LegacyGoalCard(
                  title: goal.title.get(locale),
                  hint: goal.hint.get(locale),
                  target: goal.weeklyMinutes,
                  logged: state.weeklyMinutes(goal.category),
                  source: goal.category,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _emptyGoals(AppLocalizations l10n, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          Icon(Icons.extension_outlined, size: 40, color: scheme.onSurfaceVariant),
          const SizedBox(height: 10),
          Text(l10n.noGoals, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(l10n.noGoalsHint,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// The plugin tab's OWN sidebar (not the host app navigation). A generic list
/// of plugin-supplied navigation rows; tapping one closes the drawer and
/// scrolls the tab body to a named section/card anchor. Every label and icon
/// comes from the plugin handler — the host attaches no business meaning.
class _TabSidebarDrawer extends StatelessWidget {
  const _TabSidebarDrawer({
    required this.sidebar,
    required this.title,
    required this.locale,
    required this.onNavigate,
  });

  final PluginTabSidebar sidebar;
  final String title;
  final String locale;
  final void Function(String target) onNavigate;

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final item in sidebar.items)
                    ListTile(
                      leading: item.icon.isEmpty
                          ? null
                          : Icon(pluginIcon(item.icon), size: 22),
                      title: Text(item.label.get(locale)),
                      onTap: () => onNavigate(item.target),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Live tab content: goal grid + timeline + achievement calendar.
/// The month selector re-invokes the handler with a `{month: 'YYYY-MM'}` payload.
class _TabContent extends StatefulWidget {
  const _TabContent({
    required this.record,
    required this.handler,
    required this.goals,
    required this.onSidebar,
    required this.anchorFor,
  });

  final PluginRecord record;
  final String handler;
  final List<PluginGoal> goals;
  final void Function(PluginTabSidebar sidebar) onSidebar;
  final GlobalKey Function(String id) anchorFor;

  @override
  State<_TabContent> createState() => _TabContentState();
}

class _TabContentState extends State<_TabContent> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  int _reloadToken = 0;

  void _bump() => setState(() => _reloadToken++);

  /// Two-phase declarative form flow: invoke getHandler with a `{kind,...}`
  /// payload to obtain the form definition, render [PluginFormSheet], then
  /// invoke saveHandler with the collected `values`. The host never interprets
  /// field semantics — the plugin owns kinds, labels and validation meaning.
  Future<void> _openForm(
    BuildContext context, {
    required String? getHandler,
    required String? saveHandler,
    required Map<String, dynamic> basePayload,
  }) async {
    final spec = PluginOpenForm.fromJson(<String, dynamic>{
      'getHandler': getHandler,
      'saveHandler': saveHandler,
      'basePayload': basePayload,
    });
    if (spec == null) return;
    await openPluginForm(
      context,
      pluginId: widget.record.manifest.id,
      spec: spec,
      onSubmitted: _bump,
    );
  }

  /// Runs a generic grid action. Like every other host action seam, an action
  /// either carries an inline `openForm` or invokes its handler, whose result
  /// may itself contain an `openForm` block. The host reads no business meaning.
  Future<void> _runGridAction(BuildContext context, PluginCardAction action) async {
    final pluginId = widget.record.manifest.id;
    if (action.openForm != null) {
      await openPluginForm(
        context,
        pluginId: pluginId,
        spec: action.openForm!,
        onSubmitted: _bump,
      );
      return;
    }
    if (action.handler.isEmpty) return;
    final result = await context.read<AppState>().invokePlugin(
          pluginId, action.handler, action.payload);
    if (!context.mounted) return;
    final opened = await maybeOpenFormFromResult(
      context,
      pluginId: pluginId,
      result: result,
      onSubmitted: _bump,
    );
    if (!opened) _bump();
  }

  PluginGoal _goalFor(Map<String, dynamic> row, AppLocalizations l10n) {
    final id = row['id'] as String? ?? '';
    for (final goal in widget.goals) {
      if (goal.id == id) return goal;
    }
    return PluginGoal(
      id: id,
      category: row['category'] as String? ?? 'general',
      weeklyMinutes: 0,
      title: LocalizedText(en: id, zh: id),
      hint: const LocalizedText(en: '', zh: ''),
    );
  }

  String _monthKey() =>
      '${_month.year.toString().padLeft(4, '0')}-${_month.month.toString().padLeft(2, '0')}';

  String _monthLabel(AppLocalizations l10n) {
    final names = <String>[
      l10n.monthJanuary, l10n.monthFebruary, l10n.monthMarch, l10n.monthApril,
      l10n.monthMay, l10n.monthJune, l10n.monthJuly, l10n.monthAugust,
      l10n.monthSeptember, l10n.monthOctober, l10n.monthNovember, l10n.monthDecember,
    ];
    final name = names[_month.month - 1];
    return l10n.localeName.toLowerCase().startsWith('zh')
        ? '${_month.year}年$name'
        : '$name ${_month.year}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return PluginInvokeBuilder(
      pluginId: widget.record.manifest.id,
      handler: widget.handler,
      payload: <String, dynamic>{'month': _monthKey()},
      token: _reloadToken,
      loading: const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      ),
      builder: (context, data) {
        final goalRows = (data['goals'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        final board = data['board'] is Map
            ? Map<String, dynamic>.from(data['board'] as Map)
            : null;
        final timeline = data['timeline'] is Map
            ? Map<String, dynamic>.from(data['timeline'] as Map)
            : null;
        final calendar = data['calendar'] is Map
            ? Map<String, dynamic>.from(data['calendar'] as Map)
            : null;
        final habits = data['habits'] is Map
            ? Map<String, dynamic>.from(data['habits'] as Map)
            : null;
        final schedule = data['schedule'] is Map
            ? Map<String, dynamic>.from(data['schedule'] as Map)
            : null;
        final goalsEditor = data['goalsEditor'] is Map
            ? Map<String, dynamic>.from(data['goalsEditor'] as Map)
            : null;
        final cards = (data['cards'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => PluginCardPayload.fromJson(Map<String, dynamic>.from(e)))
            .where((p) => p.hasGenericContent)
            .toList();
        final grid = data['grid'] is Map
            ? PluginGridPayload.fromJson(Map<String, dynamic>.from(data['grid'] as Map))
            : null;

        // Publish the plugin tab's own sidebar declaration. Host reads no
        // business meaning — it just renders rows and scrolls to anchors.
        widget.onSidebar(PluginTabSidebar.fromJson(data['tabSidebar']));

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KeyedSubtree(
              key: widget.anchorFor('goals'),
              child: SectionHeader(title: l10n.weeklyGoal),
            ),
            if (goalRows.isNotEmpty)
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.92,
                children: [
                  for (final row in goalRows)
                    _GoalTile(row: row, manifestGoal: _goalFor(row, l10n)),
                ],
              )
            else
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.92,
                children: [
                  for (final goal in widget.goals)
                    _GoalTile(
                      row: <String, dynamic>{
                        'id': goal.id,
                        'category': goal.category,
                        'minutes': <String, dynamic>{
                          'value': context.read<AppState>().weeklyMinutes(goal.category),
                          'target': goal.weeklyMinutes,
                        },
                      },
                      manifestGoal: goal,
                    ),
                ],
              ),
            if (goalsEditor != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(l10n.edit),
                  onPressed: () => _openForm(
                    context,
                    getHandler: goalsEditor['getHandler'] as String?,
                    saveHandler: goalsEditor['saveHandler'] as String?,
                    basePayload: <String, dynamic>{
                      'kind': goalsEditor['kind'] ?? 'goal',
                    },
                  ),
                ),
              ),
            if (board != null && (board['columns'] as List? ?? const <dynamic>[]).isNotEmpty) ...[
              const SizedBox(height: 18),
              KeyedSubtree(
                key: widget.anchorFor('board'),
                child: SectionHeader(title: l10n.boardTitle),
              ),
              _Board(board: board),
            ],
            if (timeline != null) ...[
              const SizedBox(height: 18),
              KeyedSubtree(
                key: widget.anchorFor('timeline'),
                child: SectionHeader(title: l10n.timelineTitle),
              ),
              _TimelineSection(record: widget.record, section: timeline, onChanged: _bump),
            ],
            if (calendar != null) ...[
              const SizedBox(height: 18),
              KeyedSubtree(
                key: widget.anchorFor('calendar'),
                child: SectionHeader(title: l10n.calendarTitle),
              ),
              _CalendarSection(
                record: widget.record,
                section: calendar,
                month: _month,
                monthLabel: _monthLabel(l10n),
                onPrev: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
                onNext: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
              ),
            ],
            if (habits != null) ...[
              const SizedBox(height: 18),
              KeyedSubtree(
                key: widget.anchorFor('habits'),
                child: SectionHeader(title: l10n.habitsTitle),
              ),
              _HabitsSection(
                record: widget.record,
                section: habits,
                onChanged: _bump,
                onOpenForm: (payload) => _openForm(
                  context,
                  getHandler: habits['editHandler'] as String?,
                  saveHandler: habits['saveHandler'] as String?,
                  basePayload: payload,
                ),
              ),
            ],
            if (schedule != null) ...[
              const SizedBox(height: 18),
              KeyedSubtree(
                key: widget.anchorFor('schedule'),
                child: SectionHeader(title: l10n.scheduleTitle),
              ),
              _ScheduleSection(
                record: widget.record,
                section: schedule,
                onChanged: _bump,
                onOpenForm: (payload) => _openForm(
                  context,
                  getHandler: schedule['addHandler'] as String?,
                  saveHandler: schedule['saveHandler'] as String?,
                  basePayload: payload,
                ),
              ),
            ],
            if (grid != null && !grid.isEmpty) ...[
              const SizedBox(height: 18),
              KeyedSubtree(
                key: widget.anchorFor(grid.anchor ?? 'grid'),
                child: PluginGridSection(
                  payload: grid,
                  locale: l10n.localeName,
                  onAction: (action) => _runGridAction(context, action),
                ),
              ),
            ],
            for (var i = 0; i < cards.length; i++) ...[
              const SizedBox(height: 18),
              KeyedSubtree(
                key: widget.anchorFor(cards[i].anchor ?? 'card-$i'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (cards[i].title != null && cards[i].title!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(cards[i].title!,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w800)),
                      ),
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        border: Border.all(color: Theme.of(context).colorScheme.outline),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: PluginCardBody(
                        pluginId: widget.record.manifest.id,
                        payload: cards[i],
                        onChanged: _bump,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Today's time-line: what was done between which hours, with delete and an
/// add form driven by the plugin's span handlers.
class _TimelineSection extends StatelessWidget {
  const _TimelineSection({required this.record, required this.section, required this.onChanged});

  final PluginRecord record;
  final Map<String, dynamic> section;
  final VoidCallback onChanged;

  List<Map<String, dynamic>> get _spans => (section['spans'] as List? ?? const <dynamic>[])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();

  List<Map<String, dynamic>> get _categories => (section['categories'] as List? ?? const <dynamic>[])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();

  /// The optional "today focus" bar is shown only when the plugin supplies at
  /// least one of its four generic fields. All absent means no bar (zero
  /// regression for existing timelines).
  bool get _hasFocusBar =>
      section['now'] is Map ||
      section['next'] is Map ||
      section['tasksDone'] != null ||
      section['tasksOpen'] != null;

  String _categoryTitle(String? id, AppLocalizations l10n) {
    for (final category in _categories) {
      if (category['id'] == id) {
        final title = category['title'];
        if (title is String && title.isNotEmpty) return title;
      }
    }
    return id ?? '';
  }

  Future<void> _delete(BuildContext context, Map<String, dynamic> span) async {
    final l10n = AppLocalizations.of(context);
    final state = context.read<AppState>();
    final deleteHandler = section['deleteHandler'] as String?;
    if (deleteHandler == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteSpan),
        content: Text('${span['startAt']}–${span['endAt']} · ${_categoryTitle(span['category'] as String?, l10n)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.delete)),
        ],
      ),
    );
    if (confirmed != true) return;
    await state.invokePlugin(record.manifest.id, deleteHandler,
        <String, dynamic>{'id': span['id']});
    onChanged();
  }

  Future<void> _openAddForm(BuildContext context) async {
    final state = context.read<AppState>();
    final addHandler = section['addHandler'] as String?;
    if (addHandler == null) return;
    final span = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SpanFormSheet(categories: _categories),
    );
    if (span == null) return;
    await state.invokePlugin(record.manifest.id, addHandler, span);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).spanSaved)),
      );
    }
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final spans = _spans;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          if (_hasFocusBar) _TodayFocusBar(section: section, l10n: l10n),
          if (spans.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(l10n.timelineEmpty,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            )
          else
            for (final span in spans)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _SpanRow(
                  span: span,
                  categoryTitle: _categoryTitle(span['category'] as String?, l10n),
                  canDelete: section['deleteHandler'] != null &&
                      span['deletable'] != false,
                  onDelete: () => _delete(context, span),
                ),
              ),
          const SizedBox(height: 4),
          if (section['addHandler'] != null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _openAddForm(context),
                icon: const Icon(Icons.schedule, size: 16),
                label: Text(l10n.logSpan),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(color: scheme.outline),
                  foregroundColor: scheme.onSurface,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One time-line row: "09:00–10:30 · category · note · minutes".
class _SpanRow extends StatelessWidget {
  const _SpanRow({
    required this.span,
    required this.categoryTitle,
    required this.canDelete,
    required this.onDelete,
  });

  final Map<String, dynamic> span;
  final String categoryTitle;
  final bool canDelete;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final minutes = (span['minutes'] as num?)?.toInt() ?? 0;
    final note = span['note'] as String? ?? '';
    final todoId = span['todoId'] as String?;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Text('${span['startAt']}–${span['endAt']}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: [])),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(categoryTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: scheme.onSurface)),
                if (note.isNotEmpty)
                  Text(note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          Text('$minutes′', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          if (todoId != null)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Icon(Icons.link, size: 12, color: scheme.onSurfaceVariant),
            ),
          if (canDelete)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onDelete,
              child: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Icon(Icons.close, size: 14, color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

/// Optional "today focus" header for a timeline. A compact row carrying up to
/// three generic pieces: `now` (highlighted), `next` and a task count. Every
/// label/time is plugin-supplied; the host only wraps them in generic l10n
/// labels and applies a highlight to the `now` segment. No business meaning is
/// attached to any value.
class _TodayFocusBar extends StatelessWidget {
  const _TodayFocusBar({required this.section, required this.l10n});

  final Map<String, dynamic> section;
  final AppLocalizations l10n;

  Map<String, dynamic>? _part(String key) {
    final raw = section[key];
    if (raw is! Map) return null;
    return Map<String, dynamic>.from(raw);
  }

  String _timeRange(Map<String, dynamic> part) {
    final start = part['startAt'] as String? ?? '';
    final end = part['endAt'] as String? ?? '';
    if (start.isEmpty) return '';
    return end.isEmpty ? start : '$start–$end';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final now = _part('now');
    final next = _part('next');
    final tasksDone = (section['tasksDone'] as num?)?.toInt();
    final tasksOpen = (section['tasksOpen'] as num?)?.toInt();
    final hasTasks = tasksDone != null || tasksOpen != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (now != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: scheme.primary.withValues(alpha: 0.5)),
              ),
              child: Text(
                [
                  l10n.timelineNow,
                  now['title'] as String? ?? '',
                  _timeRange(now),
                ].where((s) => s.isNotEmpty).join(' '),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: scheme.primary),
              ),
            ),
          if (next != null)
            Text(
              [
                l10n.timelineNext,
                next['title'] as String? ?? '',
                _timeRange(next),
              ].where((s) => s.isNotEmpty).join(' '),
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          if (hasTasks)
            Text(
              '${l10n.timelineTasks} ${tasksDone ?? 0}/${(tasksDone ?? 0) + (tasksOpen ?? 0)}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

/// Add-span form: category chips, start/end time pickers, optional note.
/// Returns the payload map for the plugin's add handler.
class _SpanFormSheet extends StatefulWidget {
  const _SpanFormSheet({required this.categories});

  final List<Map<String, dynamic>> categories;

  @override
  State<_SpanFormSheet> createState() => _SpanFormSheetState();
}

class _SpanFormSheetState extends State<_SpanFormSheet> {
  String? _category;
  TimeOfDay _start = TimeOfDay.now();
  TimeOfDay _end = TimeOfDay.now();
  final _noteController = TextEditingController();

  String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _pick(bool isStart) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart ? _start : _end,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null) setState(() => isStart ? _start = picked : _end = picked);
  }

  void _submit() {
    if (_category == null) return;
    final startMinutes = _start.hour * 60 + _start.minute;
    final endMinutes = _end.hour * 60 + _end.minute;
    if (endMinutes <= startMinutes) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).spanEndBeforeStart)),
      );
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'category': _category,
      'startAt': _fmt(_start),
      'endAt': _fmt(_end),
      'note': _noteController.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.logSpan, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            if (widget.categories.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final category in widget.categories)
                    ChoiceChip(
                      label: Text('${category['title'] ?? category['id']}'),
                      selected: _category == category['id'],
                      onSelected: (_) => setState(() => _category = category['id'] as String),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pick(true),
                    icon: const Icon(Icons.play_arrow, size: 16),
                    label: Text('${l10n.spanStart} ${_fmt(_start)}'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pick(false),
                    icon: const Icon(Icons.stop, size: 16),
                    label: Text('${l10n.spanEnd} ${_fmt(_end)}'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _noteController,
              decoration: InputDecoration(hintText: l10n.spanNote),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _category == null ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.onSurface,
                  foregroundColor: scheme.surface,
                ),
                child: Text(l10n.logSpan),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Achievement month calendar: one grid per month, cells show whether the
/// day reached its goal share. Month switching is host-side state; the data
/// comes from the handler for the selected month.
class _CalendarSection extends StatelessWidget {
  const _CalendarSection({
    required this.record,
    required this.section,
    required this.month,
    required this.monthLabel,
    required this.onPrev,
    required this.onNext,
  });

  final PluginRecord record;
  final Map<String, dynamic> section;
  final DateTime month;
  final String monthLabel;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  List<String> _weekdayLabels(AppLocalizations l10n, bool startsMonday) {
    const zhShort = ['一', '二', '三', '四', '五', '六', '日'];
    const enShort = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
    const zhSundayFirst = ['日', '一', '二', '三', '四', '五', '六'];
    const enSundayFirst = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
    final isZh = l10n.localeName.toLowerCase().startsWith('zh');
    return startsMonday
        ? (isZh ? zhShort : enShort)
        : (isZh ? zhSundayFirst : enSundayFirst);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.read<AppState>();
    final days = (section['days'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final achieved = (section['achieved'] as num?)?.toInt() ?? 0;
    final tracked = (section['tracked'] as num?)?.toInt() ?? 0;
    final startsMonday = state.weekStartsOnMonday;
    final labels = _weekdayLabels(l10n, startsMonday);

    // Build the month grid: leading blanks shift day 1 onto its weekday.
    final firstDay = DateTime(month.year, month.month, 1);
    final firstWeekday = firstDay.weekday; // 1 = Monday ... 7 = Sunday
    final leadingBlanks = startsMonday ? firstWeekday - 1 : firstWeekday % 7;
    final cells = <Map<String, dynamic>?>[
      for (var i = 0; i < leadingBlanks; i++) null,
      ...days.map((d) => d),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onPrev,
                icon: const Icon(Icons.chevron_left, size: 18),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(monthLabel,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    Text(l10n.achievedSummary(achieved, tracked),
                        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onNext,
                icon: const Icon(Icons.chevron_right, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final label in labels)
                Expanded(
                  child: Center(
                    child: Text(label,
                        style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var row = 0; row < cells.length / 7; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  for (var col = row * 7; col < row * 7 + 7; col++)
                    Expanded(
                      child: _CalendarCell(
                        day: col < cells.length ? cells[col] : null,
                        scheme: scheme,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One day cell: filled ring when achieved, subtle dot when there were
/// minutes but no achievement, plain number otherwise. Today is outlined.
class _CalendarCell extends StatelessWidget {
  const _CalendarCell({required this.day, required this.scheme});

  final Map<String, dynamic>? day;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    if (day == null) return const SizedBox(height: 34);

    final date = day!['date'] as String? ?? '';
    final dayNumber = int.tryParse(date.length >= 10 ? date.substring(8, 10) : '') ?? 0;
    final minutes = (day!['minutes'] as num?)?.toInt() ?? 0;
    final achieved = day!['achieved'] == true;
    final isToday = day!['today'] == true;
    final isFuture = day!['future'] == true;

    final labelColor = isFuture
        ? scheme.outlineVariant
        : achieved
            ? scheme.onPrimary
            : scheme.onSurface;
    final background = achieved
        ? scheme.primary
        : minutes > 0
            ? scheme.primary.withAlpha(70)
            : Colors.transparent;
    final ring = isToday
        ? Border.all(color: scheme.primary, width: 1.6)
        : Border.all(color: scheme.outlineVariant, width: achieved ? 0 : 1);

    return Center(
      child: Container(
        width: 30,
        height: 30,
        margin: const EdgeInsets.symmetric(vertical: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background,
          shape: BoxShape.circle,
          border: ring,
        ),
        child: Text('$dayNumber',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: labelColor)),
      ),
    );
  }
}

/// Compact goal card: title, streak badge, minutes progress, a 7-day
/// activity strip and the task completion line.
class _GoalTile extends StatelessWidget {
  const _GoalTile({required this.row, required this.manifestGoal});

  final Map<String, dynamic> row;
  final PluginGoal manifestGoal;

  int _int(Map<String, dynamic> map, String key) =>
      (map[key] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final locale = l10n.localeName;

    // Plugin-provided goal rows carry their own title (e.g. user-created goals
    // whose id has no manifest entry); only fall back to the manifest title.
    final title = (row['title'] as String?) ?? manifestGoal.title.get(locale);
    final minutes = row['minutes'] is Map
        ? Map<String, dynamic>.from(row['minutes'] as Map)
        : const <String, dynamic>{};
    final tasks = row['tasks'] is Map
        ? Map<String, dynamic>.from(row['tasks'] as Map)
        : const <String, dynamic>{};
    final streak = _int(row, 'streakDays');
    final value = _int(minutes, 'value');
    final target = _int(minutes, 'target') > 0
        ? _int(minutes, 'target')
        : manifestGoal.weeklyMinutes;
    final progress = target > 0 ? (value / target).clamp(0.0, 1.0) : 0.0;
    final week = (minutes['week'] as List? ?? const <dynamic>[])
        .map((e) => (e as num?)?.toInt() ?? 0)
        .toList();
    while (week.length < 7) {
      week.add(0);
    }
    final taskDone = _int(tasks, 'done');
    final taskTotal = _int(tasks, 'total');

    final peak = week.fold<int>(0, (m, v) => v > m ? v : m);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outline),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
              if (streak > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    border: Border.all(color: scheme.outline),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(l10n.streakShort(streak),
                      style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                ),
            ],
          ),
          const Spacer(),
          RichText(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            text: TextSpan(
              style: DefaultTextStyle.of(context).style,
              children: [
                TextSpan(text: '$value',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                TextSpan(
                    text: ' / $target ${l10n.minutesShort}',
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: scheme.outlineVariant,
              color: scheme.primary,
            ),
          ),
          const Spacer(),
          Row(
            children: [
              for (var i = 0; i < 7; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                _ActivityDot(minutes: week[i], peak: peak, isToday: i == 6, scheme: scheme),
              ],
            ],
          ),
          const SizedBox(height: 6),
          if (taskTotal > 0)
            Row(
              children: [
                Icon(Icons.check_circle_outline, size: 12, color: scheme.onSurfaceVariant),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(l10n.goalTasksDone(taskDone, taskTotal),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                ),
              ],
            )
          else
            Text(manifestGoal.hint.get(locale),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// One of the seven day-cells in a goal card's activity strip: bar height
/// scales with the day's minutes, today gets an outlined cell.
class _ActivityDot extends StatelessWidget {
  const _ActivityDot({
    required this.minutes,
    required this.peak,
    required this.isToday,
    required this.scheme,
  });

  final int minutes;
  final int peak;
  final bool isToday;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final relative = peak > 0 ? (minutes / peak).clamp(0.0, 1.0) : 0.0;
    final height = minutes > 0 ? 4.0 + 14.0 * relative : 4.0;
    final color = minutes > 0
        ? scheme.primary.withAlpha((90 + 165 * relative).round())
        : scheme.outlineVariant;
    return Container(
      width: 16,
      height: 20,
      alignment: Alignment.bottomCenter,
      decoration: isToday
          ? BoxDecoration(
              border: Border.all(color: scheme.outline),
              borderRadius: BorderRadius.circular(4),
            )
          : null,
      child: Container(
        width: 10,
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// Kanban board rendered from the plugin handler's columns.
class _Board extends StatelessWidget {
  const _Board({required this.board});

  final Map<String, dynamic> board;

  String _columnTitle(String? id, String? custom, AppLocalizations l10n) {
    if (custom != null && custom.isNotEmpty) return custom;
    return switch (id) {
      'today' => l10n.boardToday,
      'upcoming' => l10n.boardUpcoming,
      'done' => l10n.boardDone,
      _ => id ?? '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final columns = (board['columns'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < columns.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _BoardColumn(
              title: _columnTitle(
                columns[i]['id'] as String?,
                columns[i]['title'] as String?,
                l10n,
              ),
              items: (columns[i]['tasks'] as List? ?? const <dynamic>[])
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList(),
            ),
          ),
        ],
      ],
    );
  }
}

class _BoardColumn extends StatelessWidget {
  const _BoardColumn({required this.title, required this.items});

  final String title;
  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.read<AppState>();

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              Text('${items.length}',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(l10n.boardEmpty,
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            )
          else
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _BoardCard(item: item, state: state),
              ),
        ],
      ),
    );
  }
}

/// A single task chip inside a board column. Tap opens the editor; the
/// trailing icon toggles completion.
class _BoardCard extends StatelessWidget {
  const _BoardCard({required this.item, required this.state});

  final Map<String, dynamic> item;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final todo = Todo.fromJson(Map<String, dynamic>.from(item));
    final done = todo.done;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _openEditor(context, todo),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    todo.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      decoration: done ? TextDecoration.lineThrough : null,
                      color: done ? scheme.onSurfaceVariant : null,
                    ),
                  ),
                  if (todo.estimatedMinutes > 0 || todo.isImportant || todo.myDay)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          if (todo.myDay)
                            Icon(Icons.wb_sunny_outlined, size: 11, color: scheme.onSurfaceVariant),
                          if (todo.isImportant)
                            Icon(Icons.star_border, size: 11, color: scheme.onSurfaceVariant),
                          if (todo.estimatedMinutes > 0) ...[
                            const SizedBox(width: 4),
                            Text('${todo.loggedMinutes}/${todo.estimatedMinutes}',
                                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => state.toggleTodo(todo.id),
            child: Icon(
              done ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 16,
              color: done ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openEditor(BuildContext context, Todo todo) async {
    final result = await showModalBottomSheet<Todo>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TodoEditorSheet(existing: todo, defaultListId: todo.listId),
    );
    if (result == null) return;
    await state.updateTodo(result);
  }
}

/// Legacy full-width goal card, kept for plugins without a tab handler.
class _LegacyGoalCard extends StatelessWidget {
  const _LegacyGoalCard({
    required this.title,
    required this.hint,
    required this.target,
    required this.logged,
    required this.source,
  });

  final String title;
  final String hint;
  final int target;
  final int logged;
  final String source;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final progress = target == 0 ? 0.0 : (logged / target).clamp(0.0, 1.0);
    final hours = logged / 60;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outline),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              Text('$logged / $target ${l10n.minutesShort}',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
          ),
          if (hint.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(hint, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant, height: 1.4)),
          ],
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: scheme.outlineVariant,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${hours.toStringAsFixed(1)} ${l10n.hoursShort} · $source',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _logTime(context, source),
              icon: const Icon(Icons.timer_outlined, size: 16),
              label: Text(l10n.logTime),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                side: BorderSide(color: scheme.outline),
                foregroundColor: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Logs time against the plugin category that owns this goal.
  Future<void> _logTime(BuildContext context, String category) async {
    final state = context.read<AppState>();
    final minutes = await showModalBottomSheet<int>(
      context: context,
      builder: (sheetContext) => _LogSheet(category: category),
    );
    if (minutes == null || minutes <= 0) return;
    await state.logMinutes(category, minutes);
  }
}

/// Sheet that asks how many minutes were spent on a plugin goal.
class _LogSheet extends StatefulWidget {
  const _LogSheet({required this.category});

  final String category;

  @override
  State<_LogSheet> createState() => _LogSheetState();
}

class _LogSheetState extends State<_LogSheet> {
  static const _options = <int>[15, 30, 45, 60, 90, 120];
  int _selected = 30;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.logTime,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(widget.category,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in _options)
                  ChoiceChip(
                    label: Text('$option ${l10n.minutesShort}'),
                    selected: _selected == option,
                    onSelected: (_) => setState(() => _selected = option),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(_selected),
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.onSurface,
                  foregroundColor: scheme.surface,
                ),
                child: Text(l10n.logTime),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Daily habits contributed by a plugin: today's checklist with a toggle
/// (the plugin records the check-in via `checkHandler`) and a per-item edit
/// button that opens the declarative form flow. All labels/icons come from the
/// handler; the host never hard-codes a habit or category name.
class _HabitsSection extends StatelessWidget {
  const _HabitsSection({
    required this.record,
    required this.section,
    required this.onChanged,
    required this.onOpenForm,
  });

  final PluginRecord record;
  final Map<String, dynamic> section;
  final VoidCallback onChanged;

  /// Opens the plugin form sheet with `{kind, itemId?}` payload.
  final Future<void> Function(Map<String, dynamic> payload) onOpenForm;

  List<Map<String, dynamic>> get _today =>
      (section['today'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  Future<void> _toggle(BuildContext context, Map<String, dynamic> habit) async {
    final handler = section['checkHandler'] as String?;
    if (handler == null) return;
    final state = context.read<AppState>();
    await state.invokePlugin(record.manifest.id, handler,
        <String, dynamic>{'id': habit['id']});
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final rows = _today;
    final editKind = section['editKind'] ?? 'habit';
    final canEdit = section['editHandler'] != null && section['saveHandler'] != null;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: rows.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(l10n.habitsEmpty,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            )
          : Column(
              children: [
                for (final habit in rows)
                  _HabitRow(
                    habit: habit,
                    canEdit: canEdit,
                    onToggle: () => _toggle(context, habit),
                    onEdit: () => onOpenForm(<String, dynamic>{
                      'kind': editKind,
                      'itemId': habit['id'],
                    }),
                  ),
              ],
            ),
    );
  }
}

class _HabitRow extends StatelessWidget {
  const _HabitRow({
    required this.habit,
    required this.canEdit,
    required this.onToggle,
    required this.onEdit,
  });

  final Map<String, dynamic> habit;
  final bool canEdit;
  final VoidCallback onToggle;
  final Future<void> Function() onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = habit['done'] == true;
    final estimate = habit['estimateMinutes'];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              done ? Icons.check_circle : Icons.radio_button_unchecked,
              color: done ? scheme.primary : scheme.onSurfaceVariant,
            ),
            onPressed: onToggle,
            tooltip: habit['title'] as String?,
          ),
          Icon(pluginIcon(habit['icon'] as String? ?? ''),
              size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  habit['title'] as String? ?? '',
                  style: TextStyle(
                    fontSize: 13,
                    decoration: done ? TextDecoration.lineThrough : null,
                    color: done ? scheme.onSurfaceVariant : scheme.onSurface,
                  ),
                ),
                if (estimate is num)
                  Text('$estimate min',
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          if (canEdit)
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 18),
              onPressed: () => onEdit(),
              tooltip: AppLocalizations.of(context).edit,
            ),
        ],
      ),
    );
  }
}

/// Schedule contributed by a plugin: time blocks grouped by date (today and
/// future), each with an optional delete; a "New" button opens the declarative
/// add-form flow. Categories are resolved through the handler's `categories`
/// map so the host stays agnostic of specific category names.
class _ScheduleSection extends StatelessWidget {
  const _ScheduleSection({
    required this.record,
    required this.section,
    required this.onChanged,
    required this.onOpenForm,
  });

  final PluginRecord record;
  final Map<String, dynamic> section;
  final VoidCallback onChanged;
  final Future<void> Function(Map<String, dynamic> payload) onOpenForm;

  List<Map<String, dynamic>> get _entries =>
      (section['entries'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  List<Map<String, dynamic>> get _categories =>
      (section['categories'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  String _categoryTitle(String? id) {
    for (final category in _categories) {
      if (category['id'] == id) {
        final title = category['title'];
        if (title is String && title.isNotEmpty) return title;
      }
    }
    return id ?? '';
  }

  Future<void> _delete(BuildContext context, Map<String, dynamic> entry) async {
    final handler = section['deleteHandler'] as String?;
    if (handler == null) return;
    final state = context.read<AppState>();
    await state.invokePlugin(record.manifest.id, handler,
        <String, dynamic>{'id': entry['id']});
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final entries = _entries;
    final addKind = section['addKind'] ?? 'schedule';
    final canDelete = section['deleteHandler'] != null;

    // Group by date, keep chronological order.
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final entry in entries) {
      final date = entry['date'] as String? ?? '';
      grouped.putIfAbsent(date, () => <Map<String, dynamic>>[]).add(entry);
    }
    final dates = grouped.keys.toList()..sort();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outline),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(l10n.scheduleEmpty,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            )
          else
            for (final date in dates) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 2),
                child: Text(date,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary)),
              ),
              for (final entry in grouped[date]!)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 92,
                      child: Text(
                        '${entry['startAt'] ?? ''}${entry['endAt'] != null ? '–${entry['endAt']}' : ''}',
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(entry['title'] as String? ?? '',
                              style: const TextStyle(fontSize: 13)),
                          if ((entry['note'] as String? ?? '').isNotEmpty)
                            Text(entry['note'] as String,
                                style: TextStyle(
                                    fontSize: 11, color: scheme.onSurfaceVariant)),
                          if (_categoryTitle(entry['category'] as String?).isNotEmpty)
                            Text(_categoryTitle(entry['category'] as String?),
                                style: TextStyle(
                                    fontSize: 11, color: scheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    if (canDelete)
                      IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () => _delete(context, entry),
                        tooltip: l10n.delete,
                      ),
                  ],
                ),
            ],
          const SizedBox(height: 6),
          if (section['addHandler'] != null && section['saveHandler'] != null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: Text(l10n.addItem),
                onPressed: () => onOpenForm(<String, dynamic>{'kind': addKind}),
              ),
            ),
        ],
      ),
    );
  }
}
