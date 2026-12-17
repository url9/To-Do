import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/models/plugin_card.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/plugin_card_body.dart';
import 'package:todo/widgets/plugin_invoke.dart';
import 'package:todo/widgets/progress_ring.dart';
import 'package:todo/widgets/pull_down_tray.dart';
import 'package:todo/widgets/quick_action_tray.dart';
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
  /// Bumped after a quick action fires so the pull-down tray collapses.
  final ValueNotifier<int> _collapseTray = ValueNotifier<int>(0);

  @override
  void dispose() {
    _collapseTray.dispose();
    super.dispose();
  }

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

    return PullDownTray(
      enabled: state.quickActionsTrayEnabled,
      fillScreen: true,
      collapseSignal: _collapseTray,
      tray: QuickActionTray(
        onAction: () => _collapseTray.value++,
      ),
      child: Scaffold(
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
      floatingActionButton: _UpwardFabMenu(
        items: [
          _FabMenuItem(icon: Icons.playlist_add, label: l10n.newList, onTap: () => _showNewListDialog(context)),
          _FabMenuItem(icon: Icons.group_add_outlined, label: l10n.newGroup, onTap: () => _showGroupSoon(context)),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
          children: [
            for (final entry in state.enabledHomeCards)
              _PluginHomeCard(record: entry.$1, card: entry.$2, dateLabel: dateLabel),
            for (final entry in state.enabledHomeMirrorCards)
              _PluginGenericCard(record: entry.$1, card: entry.$2),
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
                onLongPress: () => _showListOptions(context, list),
              ),
          ],
        ),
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
    VoidCallback? onLongPress,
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
      onLongPress: onLongPress,
    );
  }

  /// Long-press actions for a custom list: rename / duplicate / delete.
  Future<void> _showListOptions(BuildContext context, TodoList list) async {
    final l10n = AppLocalizations.of(context);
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
    final state = context.read<AppState>();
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
      if (confirmed == true) await state.deleteList(list.id);
    }
  }

  /// Dialog used both for creating a new list and for renaming an existing one.
  Future<void> _showListDialog(BuildContext context, {TodoList? existing}) async {
    final l10n = AppLocalizations.of(context);
    final state = context.read<AppState>();
    final controller = TextEditingController(text: existing?.name ?? '');
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(existing == null ? l10n.newList : l10n.editList),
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
    if (result != true) return;
    final name = controller.text.trim();
    if (name.isEmpty) return;
    if (existing == null) {
      await state.addList(name);
    } else {
      await state.renameList(existing.id, name);
    }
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

/// A single label+icon action in the FAB speed-dial menu.
class _FabMenuItem {
  const _FabMenuItem({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// Speed-dial FAB whose menu grows upward from the button.
///
/// Scaffold anchors a `floatingActionButton` by its bottom edge. Stacking the
/// FAB at the bottom of a bottom-aligned Column and inserting the menu items
/// above it makes them unfold upward, clear of the bottom navigation bar —
/// unlike MenuAnchor's default downward placement.
class _UpwardFabMenu extends StatefulWidget {
  const _UpwardFabMenu({required this.items});

  final List<_FabMenuItem> items;

  @override
  State<_UpwardFabMenu> createState() => _UpwardFabMenuState();
}

class _UpwardFabMenuState extends State<_UpwardFabMenu> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reversed = widget.items.reversed.toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_open)
          for (final item in reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: scheme.surface,
                surfaceTintColor: Colors.transparent,
                elevation: 3,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  onTap: () {
                    setState(() => _open = false);
                    item.onTap();
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(item.icon, size: 20, color: scheme.onSurface),
                        const SizedBox(width: 12),
                        Text(item.label,
                            style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        FloatingActionButton(
          onPressed: () => setState(() => _open = !_open),
          child: Icon(_open ? Icons.close : Icons.add),
        ),
      ],
    );
  }
}

/// Renders one plugin-contributed generic card. The shell (title/subtitle and
/// border) is host-owned; the body is entirely plugin-defined generic content.
/// No business meaning is attached to any of it.
class _PluginGenericCard extends StatelessWidget {
  const _PluginGenericCard({required this.record, required this.card});

  final PluginRecord record;
  final PluginCard card;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final locale = l10n.localeName;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(card.title.get(locale),
              style: const TextStyle(
                  fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.6)),
          if (card.subtitle.get(locale).isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(card.subtitle.get(locale),
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          ],
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              border: Border.all(color: scheme.outline),
              borderRadius: BorderRadius.circular(20),
            ),
            child: PluginInvokeBuilder(
              pluginId: record.manifest.id,
              handler: card.handler,
              loading: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              ),
              builder: (context, data) {
                final payload = PluginCardPayload.fromJson(data);
                if (payload.isEmpty) return const SizedBox.shrink();
                return PluginCardBody(pluginId: record.manifest.id, payload: payload);
              },
            ),
          ),
        ],
      ),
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
    final tally = state.todoTally;

    return PluginInvokeBuilder(
      pluginId: record.manifest.id,
      handler: card.handler,
      // The card shows done/total/streak: refresh when those change, not on
      // every rebuild. Re-running the handler from build() queued a fresh
      // invoke per notification and starved the serialized runtime.
      token: '$dateLabel:${tally.$1}:${tally.$2}',
      builder: (context, data) {
        final payload = PluginCardPayload.fromJson(data);
        final title = card.title.get(locale).replaceAll('{date}', dateLabel);
        if (payload.hasGenericContent) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.6)),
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
                  child: PluginCardBody(
                    pluginId: record.manifest.id,
                    payload: payload,
                  ),
                ),
              ],
            ),
          );
        }
        final done = (data['done'] as num?)?.toInt() ?? 0;
        final total = (data['total'] as num?)?.toInt() ?? 0;
        final streak = (data['streakDays'] as num?)?.toInt() ?? 0;
        final progress = total == 0 ? 0.0 : done / total;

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
