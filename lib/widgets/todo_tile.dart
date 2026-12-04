import 'package:flutter/material.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/todo.dart';

/// A single task row with completion toggle, importance star, My-Day marker,
/// due date and step progress. Long-press opens the time logger.
class TodoTile extends StatelessWidget {
  const TodoTile({
    super.key,
    required this.todo,
    required this.onToggle,
    required this.onTap,
    required this.onDelete,
    required this.onLogTime,
    this.onToggleImportant,
    this.onToggleMyDay,
  });

  final Todo todo;
  final VoidCallback onToggle;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final ValueChanged<int> onLogTime;
  final VoidCallback? onToggleImportant;
  final VoidCallback? onToggleMyDay;

  String _dueLabel(DateTime due, AppLocalizations l10n) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(due.year, due.month, due.day);
    if (target == today) return l10n.todayShort;
    if (target == today.add(const Duration(days: 1))) return l10n.tomorrowShort;
    return '${due.month}/${due.day}';
  }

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
        title: Row(
          children: [
            Expanded(
              child: Text(
                todo.title,
                style: TextStyle(
                  fontSize: 15,
                  decoration: todo.done ? TextDecoration.lineThrough : null,
                  color: todo.done ? scheme.onSurfaceVariant : scheme.onSurface,
                ),
              ),
            ),
            if (todo.isImportant)
              IconButton(
                icon: const Icon(Icons.star, size: 18, color: Colors.amber),
                tooltip: l10n.unmarkImportant,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: onToggleImportant,
              ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (todo.myDay)
                Icon(Icons.wb_sunny_outlined, size: 13, color: scheme.primary),
              if (todo.dueAt != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      todo.isOverdue ? Icons.warning_amber : Icons.calendar_today_outlined,
                      size: 12,
                      color: todo.isOverdue ? scheme.error : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      _dueLabel(todo.dueAt!, l10n),
                      style: TextStyle(
                        fontSize: 11,
                        color: todo.isOverdue ? scheme.error : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              if (todo.reminderAt != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.alarm_outlined, size: 12),
                    const SizedBox(width: 3),
                    Text(
                      '${todo.reminderAt!.hour.toString().padLeft(2, '0')}:${todo.reminderAt!.minute.toString().padLeft(2, '0')}',
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              if (!todo.repeat.isNone)
                const Icon(Icons.repeat, size: 12),
              if (todo.steps.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.checklist_outlined, size: 12),
                    const SizedBox(width: 3),
                    Text(
                      l10n.stepProgress(todo.doneSteps, todo.steps.length),
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              if (todo.estimatedMinutes > 0)
                Text('${todo.estimatedMinutes} ${l10n.minutesShort}',
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
              if (todo.loggedMinutes > 0)
                Text('+${todo.loggedMinutes}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: scheme.primary)),
            ],
          ),
        ),
        trailing: SizedBox(
          width: 48,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onToggleMyDay != null && !todo.myDay)
                IconButton(
                  icon: Icon(Icons.wb_sunny_outlined, size: 18, color: scheme.onSurfaceVariant),
                  tooltip: l10n.addToMyDay,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: onToggleMyDay,
                )
              else
                const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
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
