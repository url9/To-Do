import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/progress_ring.dart';
import 'package:todo/widgets/section_header.dart';

/// The merged home screen.
///
/// Structure (top to bottom):
///   - "To Do" title with a search icon
///   - one card per enabled plugin that contributes a home card (e.g. the
///     built-in Statistics Module); absent entirely when disabled
///   - the smart-list and custom-list navigator
/// Tapping a list pushes a task page that slides in from the right and covers
/// this screen; a back arrow returns. Plugins can drive the same navigation
/// through `openSmartList` / `openList` / `openTask` intents.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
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

  String _smartTitle(SmartList list, AppLocalizations l10n) => switch (list) {
        SmartList.myDay => l10n.smartMyDay,
        SmartList.important => l10n.smartImportant,
        SmartList.planned => l10n.smartPlanned,
        SmartList.tasks => l10n.smartTasks,
      };

  void _openTarget(AppState state, NavTarget target) =>
      state.requestNavigation(target);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = context.watch<AppState>();
    final now = DateTime.now();
    final dateLabel = '${now.month}/${now.day}';

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          IconButton(
            tooltip: l10n.searchHint,
            icon: const Icon(Icons.search),
            onPressed: () => _openTarget(state, const NavTarget('search', '')),
          ),
        ],
      ),
      floatingActionButton: MenuAnchor(
        menuChildren: [
          MenuItemButton(
            leadingIcon: const Icon(Icons.playlist_add),
            onPressed: () => _showNewListDialog(context),
            child: Text(l10n.newList),
          ),
          MenuItemButton(
            leadingIcon: const Icon(Icons.group_add_outlined),
            onPressed: () => _showGroupSoon(context),
            child: Text(l10n.newGroup),
          ),
        ],
        builder: (context, controller, child) => FloatingActionButton(
          onPressed: () {
            if (controller.isOpen) {
              controller.close();
            } else {
              controller.open();
            }
          },
          child: const Icon(Icons.add),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
          children: [
            for (final entry in state.enabledHomeCards)
              _PluginHomeCard(record: entry.$1, card: entry.$2, dateLabel: dateLabel),
            SectionHeader(title: l10n.smartLists),
            for (final smart in SmartList.values)
              _navRow(
                icon: _smartIcon(smart),
                label: _smartTitle(smart, l10n),
                count: state.countForSmartList(smart),
                showCount: state.showEmptySmartLists || state.countForSmartList(smart) > 0,
                onTap: () => _openTarget(state, NavTarget('smart', smart.name)),
              ),
            const Divider(),
            SectionHeader(title: l10n.myLists),
            for (final list in state.sortedLists)
              _navRow(
                icon: _listIcon(list.icon),
                label: list.name,
                count: state.countForList(list.id),
                showCount: true,
                onTap: () => _openTarget(state, NavTarget('list', list.id)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _navRow({
    required IconData icon,
    required String label,
    required int count,
    required bool showCount,
    required VoidCallback onTap,
  }) {
    if (!showCount) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: scheme.primary),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      trailing: count > 0
          ? Text('$count', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))
          : null,
      onTap: onTap,
    );
  }

  Future<void> _showNewListDialog(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final state = context.read<AppState>();
    final controller = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.newList),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: l10n.listNameLabel),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.create)),
        ],
      ),
    );
    if (result == true && controller.text.trim().isNotEmpty) {
      await state.addList(controller.text.trim());
    }
  }

  void _showGroupSoon(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.createGroupSoon)),
    );
  }
}

/// Renders one plugin-contributed home card. All numbers come from the plugin
/// handler through the public bridge, so a third-party plugin could contribute
/// an equivalent card using the same API.
class _PluginHomeCard extends StatelessWidget {
  const _PluginHomeCard({
    required this.record,
    required this.card,
    required this.dateLabel,
  });

  final PluginRecord record;
  final PluginHomeCard card;
  final String dateLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.read<AppState>();
    final locale = l10n.localeName;

    return FutureBuilder(
      future: state.invokePlugin(record.manifest.id, card.handler),
      builder: (context, snapshot) {
        final data = snapshot.data?.data ?? const <String, dynamic>{};
        final done = (data['done'] as num?)?.toInt() ?? 0;
        final total = (data['total'] as num?)?.toInt() ?? 0;
        final streak = (data['streakDays'] as num?)?.toInt() ?? 0;
        final progress = total == 0 ? 0.0 : done / total;
        final title = card.title.get(locale).replaceAll('{date}', dateLabel);

        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.6)),
              const SizedBox(height: 4),
              Text(card.subtitle.get(locale),
                  style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  border: Border.all(color: scheme.outline),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    ProgressRing(
                      progress: progress,
                      size: 76,
                      strokeWidth: 7,
                      child: Text('${(progress * 100).round()}%',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.cardFocus,
                              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant, letterSpacing: 1)),
                          const SizedBox(height: 6),
                          Text('$done / $total',
                              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(l10n.cardStreak(streak),
                              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
