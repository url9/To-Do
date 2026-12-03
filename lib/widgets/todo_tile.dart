import 'package:flutter/material.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/todo.dart';

/// A single task row with an inline completion toggle and time budget.
class TodoTile extends StatelessWidget {
  const TodoTile({
    super.key,
    required this.todo,
    required this.onToggle,
    required this.onTap,
    required this.onDelete,
    required this.onLogTime,
  });

  final Todo todo;
  final VoidCallback onToggle;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final ValueChanged<int> onLogTime;

  String _categoryLabel(TodoCategory category, AppLocalizations l10n) => l10n.categoryGeneral;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey(todo.id),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        onDelete();
        return false;
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: scheme.onSurface,
        child: Icon(Icons.delete_outline, color: scheme.surface),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        leading: Checkbox(value: todo.done, onChanged: (_) => onToggle()),
        title: Text(
          todo.title,
          style: TextStyle(
            fontSize: 15,
            decoration: todo.done ? TextDecoration.lineThrough : null,
            color: todo.done ? scheme.onSurfaceVariant : scheme.onSurface,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Text(
                _categoryLabel(todo.category, l10n),
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              if (todo.estimatedMinutes > 0) ...[
                const SizedBox(width: 8),
                Text('${todo.estimatedMinutes} ${l10n.minutesShort}',
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
              ],
              if (todo.loggedMinutes > 0) ...[
                const SizedBox(width: 8),
                Text('+${todo.loggedMinutes}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: scheme.primary)),
              ],
            ],
          ),
        ),
        trailing: Icon(Icons.chevron_right, size: 18, color: scheme.onSurfaceVariant),
        onTap: onTap,
        onLongPress: () => _showLogSheet(context),
      ),
    );
  }

  Future<void> _showLogSheet(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.logTime, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [15, 30, 60, 90].map(
                  (m) => ActionChip(
                    label: Text('+$m ${l10n.minutesShort}'),
                    onPressed: () => Navigator.pop(context, m),
                  ),
                ).toList(),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) onLogTime(picked);
  }
}
