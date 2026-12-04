import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/section_header.dart';
import 'package:todo/widgets/todo_editor_sheet.dart';

/// Renders a tab contributed by an installed plugin.
///
/// Two rendering paths:
///  - when the plugin contributes `tab.handler`, the tab shows live content:
///    a compact two-column goal grid (minutes, task completion, a 7-day
///    activity strip and a streak badge) plus a kanban board of the plugin's
///    tasks. All numbers come from the plugin handler through the bridge.
///  - otherwise the tab falls back to the manifest goals rendered as
///    full-width cards, exactly like earlier versions.
class PluginTabScreen extends StatelessWidget {
  const PluginTabScreen({super.key, required this.tab});

  final PluginTab tab;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = context.watch<AppState>();
    final locale = l10n.localeName;

    final plugin = state.enabledPlugins
        .where((p) => p.manifest.id == tab.pluginId)
        .toList();
    final goals = <PluginGoal>[
      for (final record in plugin) ...record.manifest.goals,
    ];

    return Scaffold(
      appBar: AppBar(title: Text(tab.title.get(locale))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          children: [
            Text(tab.title.get(locale),
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.8)),
            const SizedBox(height: 8),
            Text(l10n.pluginTabIntro,
                style: TextStyle(fontSize: 13, color: scheme(context).onSurfaceVariant, height: 1.5)),
            const SizedBox(height: 18),
            if (goals.isEmpty)
              _emptyGoals(l10n, scheme(context))
            else if (plugin.isNotEmpty && plugin.first.manifest.tabHandler != null)
              _TabContent(record: plugin.first, handler: plugin.first.manifest.tabHandler!, goals: goals)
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

  ColorScheme scheme(BuildContext context) => Theme.of(context).colorScheme;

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

/// Live tab content: goal grid + board, all numbers from the plugin handler.
class _TabContent extends StatelessWidget {
  const _TabContent({required this.record, required this.handler, required this.goals});

  final PluginRecord record;
  final String handler;
  final List<PluginGoal> goals;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = context.read<AppState>();

    return FutureBuilder(
      future: state.invokePlugin(record.manifest.id, handler),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        final data = snapshot.data?.data ?? const <String, dynamic>{};
        final goalRows = (data['goals'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        final board = data['board'] is Map
            ? Map<String, dynamic>.from(data['board'] as Map)
            : null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (goalRows.isNotEmpty) ...[
              SectionHeader(title: l10n.weeklyGoal),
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
              ),
            ] else ...[
              SectionHeader(title: l10n.weeklyGoal),
              // Handler returned no goal rows: render manifest goals as tiles
              // so the compact layout still works without live numbers.
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.92,
                children: [
                  for (final goal in goals)
                    _GoalTile(
                      row: <String, dynamic>{
                        'id': goal.id,
                        'category': goal.category,
                        'minutes': <String, dynamic>{'value': state.weeklyMinutes(goal.category), 'target': goal.weeklyMinutes},
                      },
                      manifestGoal: goal,
                    ),
                ],
              ),
            ],
            if (board != null && (board['columns'] as List? ?? const <dynamic>[]).isNotEmpty) ...[
              const SizedBox(height: 18),
              SectionHeader(title: l10n.boardTitle),
              _Board(board: board),
            ],
          ],
        );
      },
    );
  }

  PluginGoal _goalFor(Map<String, dynamic> row, AppLocalizations l10n) {
    final id = row['id'] as String? ?? '';
    for (final goal in goals) {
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
}

/// One compact goal card: title, streak badge, minutes progress, a 7-day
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

    final title = manifestGoal.title.get(locale);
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
