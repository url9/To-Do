import 'package:flutter/material.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/todo.dart';

/// Bottom sheet for creating or editing a task.
class TodoEditorSheet extends StatefulWidget {
  const TodoEditorSheet({super.key, this.existing});

  final Todo? existing;

  @override
  State<TodoEditorSheet> createState() => _TodoEditorSheetState();
}

class _TodoEditorSheetState extends State<TodoEditorSheet> {
  late final TextEditingController _title;
  late final TextEditingController _note;
  late final TextEditingController _estimate;
  late TodoCategory _category;
  late TodoPriority _priority;
  DateTime? _dueAt;

  @override
  void initState() {
    super.initState();
    final todo = widget.existing;
    _title = TextEditingController(text: todo?.title ?? '');
    _note = TextEditingController(text: todo?.note ?? '');
    _estimate = TextEditingController(text: todo?.estimatedMinutes.toString() ?? '');
    _category = todo?.category ?? TodoCategory.general;
    _priority = todo?.priority ?? TodoPriority.normal;
    _dueAt = todo?.dueAt;
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _estimate.dispose();
    super.dispose();
  }

  String _categoryLabel(TodoCategory category, AppLocalizations l10n) => l10n.categoryGeneral;

  String _priorityLabel(TodoPriority priority, AppLocalizations l10n) => switch (priority) {
        TodoPriority.low => l10n.priorityLow,
        TodoPriority.normal => l10n.priorityNormal,
        TodoPriority.high => l10n.priorityHigh,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.existing == null ? l10n.addTodo : l10n.editTodo,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _title,
              autofocus: true,
              decoration: InputDecoration(labelText: l10n.titleLabel),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLines: 3,
              decoration: InputDecoration(labelText: l10n.notesLabel),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<TodoCategory>(
                    initialValue: _category,
                    decoration: InputDecoration(labelText: l10n.categoryLabel),
                    items: TodoCategory.values
                        .map((c) => DropdownMenuItem(value: c, child: Text(_categoryLabel(c, l10n))))
                        .toList(),
                    onChanged: (v) => setState(() => _category = v ?? TodoCategory.general),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<TodoPriority>(
                    initialValue: _priority,
                    decoration: InputDecoration(labelText: l10n.priorityLabel),
                    items: TodoPriority.values
                        .map((p) => DropdownMenuItem(value: p, child: Text(_priorityLabel(p, l10n))))
                        .toList(),
                    onChanged: (v) => setState(() => _priority = v ?? TodoPriority.normal),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _estimate,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: l10n.estimateLabel),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _dueAt == null
                        ? l10n.dueLabel
                        : '${l10n.dueLabel}: ${_dueAt!.month}/${_dueAt!.day}',
                    style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
                  ),
                ),
                TextButton(onPressed: () => _pickDate(context), child: Text(_dueAt == null ? l10n.today : l10n.reset)),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.cancel)),
                const SizedBox(width: 8),
                FilledButton(onPressed: _submit, child: Text(l10n.save)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDate(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueAt ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null) setState(() => _dueAt = picked);
  }

  void _submit() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final minutes = int.tryParse(_estimate.text.trim()) ?? 0;
    final existing = widget.existing;
    final todo = Todo(
      id: existing?.id ?? '',
      title: title,
      note: _note.text.trim(),
      category: _category,
      priority: _priority,
      dueAt: _dueAt,
      estimatedMinutes: minutes,
      createdAt: existing?.createdAt ?? DateTime.now(),
      done: existing?.done ?? false,
      loggedMinutes: existing?.loggedMinutes ?? 0,
      pluginId: existing?.pluginId,
      meta: existing?.meta ?? const <String, dynamic>{},
    );
    Navigator.pop(context, todo);
  }
}
