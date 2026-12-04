import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';

/// The panel revealed by the home pull-down. It renders every quick action
/// contributed by enabled plugins (including the built-in Quick Actions
/// plugin) as a tappable icon grid, mirroring the WeChat mini-program tray.
///
/// Tapping an action either invokes its owning plugin handler (v2, full
/// public API) or falls back to the legacy declarative add-todo shortcut.
class QuickActionTray extends StatelessWidget {
  const QuickActionTray({super.key, required this.onAction});

  /// Called after an action fires so the host can collapse the tray.
  final VoidCallback onAction;

  IconData _icon(String name) => switch (name) {
        'add' => Icons.add,
        'wb_sunny' => Icons.wb_sunny_outlined,
        'star' => Icons.star_border,
        'calendar_month' => Icons.calendar_month_outlined,
        'checklist' => Icons.checklist,
        'bolt' => Icons.bolt,
        'auto_graph' => Icons.auto_graph,
        'today' => Icons.today,
        'book' => Icons.book_outlined,
        'fitness_center' => Icons.fitness_center_outlined,
        _ => Icons.bolt,
      };

  Future<void> _run(
    BuildContext context,
    AppState state,
    PluginRecord record,
    PluginAction action,
  ) async {
    if (action.isHandler) {
      await state.invokePlugin(record.manifest.id, action.handler, action.args);
    } else {
      // Legacy declarative form: create a task through a public intent.
      await state.applyIntent('addTodo', <String, dynamic>{
        'title': action.presetTitle.isNotEmpty ? action.presetTitle : action.title.get(state.locale.languageCode),
        'listId': AppState.unassignedListId,
        'myDay': action.category == 'myDay',
        'isImportant': action.category == 'important',
        'estimatedMinutes': action.estimatedMinutes,
        'meta': <String, dynamic>{'pluginCategory': action.category},
      });
    }
    if (context.mounted) onAction();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.watch<AppState>();
    final actions = state.enabledQuickActions;

    return Material(
      type: MaterialType.transparency,
      child: Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 28 + MediaQuery.of(context).padding.top,
        bottom: 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bolt, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Text(l10n.quickActions,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 18),
          if (actions.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  l10n.noQuickActions,
                  style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                ),
              ),
            )
          else
            Expanded(
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                itemCount: actions.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 18,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.82,
                ),
                itemBuilder: (context, index) {
                  final (record, action) = actions[index];
                  return _ActionTile(
                    icon: _icon(action.icon),
                    label: action.title.get(l10n.localeName),
                    scheme: scheme,
                    onTap: () => _run(context, state, record, action),
                  );
                },
              ),
            ),
        ],
      ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.scheme,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border.all(color: scheme.outline),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, size: 26, color: scheme.onSurface),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
