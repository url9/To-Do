import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/section_header.dart';

/// Renders a tab contributed by an installed plugin.
///
/// The core app has no built-in goals: everything shown here comes from the
/// plugin manifest. With no plugins installed this screen is intentionally
/// empty except for a hint, keeping the app a general todo list by default.
class PluginTabScreen extends StatelessWidget {
  const PluginTabScreen({super.key, required this.tab});

  final PluginTab tab;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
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
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant, height: 1.5)),
            const SizedBox(height: 18),
            if (goals.isEmpty)
              Padding(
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
              )
            else ...[
              SectionHeader(title: l10n.weeklyGoal),
              ...goals.map(
                (goal) => _GoalCard(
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
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({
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
