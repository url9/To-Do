import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/todo.dart';
import 'package:todo/providers/app_state.dart';
import 'package:uuid/uuid.dart';

/// Bottom sheet for creating or editing a task with full Microsoft-To-Do-style
/// fields: importance, My Day, due date+time, reminder, recurrence and steps.
class TodoEditorSheet extends StatefulWidget {
  const TodoEditorSheet({
    super.key,
    this.existing,
    this.defaultListId,
    this.presetMyDay = false,
    this.presetImportant = false,
    this.presetDueAt,
  });

  final Todo? existing;
  final String? defaultListId;
  final bool presetMyDay;
  final bool presetImportant;
  final DateTime? presetDueAt;

  @override
  State<TodoEditorSheet> createState() => _TodoEditorSheetState();
}

class _TodoEditorSheetState extends State<TodoEditorSheet> {
  static const _uuid = Uuid();

  late final TextEditingController _title;
  late final TextEditingController _note;
  late final TextEditingController _estimate;
  late final TextEditingController _step;
  late TodoPriority _priority;
  late bool _isImportant;
  late bool _myDay;
  late String _listId;
  DateTime? _dueAt;
  DateTime? _reminderAt;
  late RepeatRule _repeat;
  late List<TodoStep> _steps;

  @override
  void initState() {
    super.initState();
    final todo = widget.existing;
    _title = TextEditingController(text: todo?.title ?? '');
    _note = TextEditingController(text: todo?.note ?? '');
    _estimate = TextEditingController(text: todo?.estimatedMinutes.toString() ?? '');
    _step = TextEditingController();
    _priority = todo?.priority ?? TodoPriority.normal;
    _isImportant = todo?.isImportant ?? widget.presetImportant;
    _myDay = todo?.myDay ?? widget.presetMyDay;
    _listId = todo?.listId ?? widget.defaultListId ?? AppState.unassignedListId;
    _dueAt = todo?.dueAt ?? widget.presetDueAt;
    _reminderAt = todo?.reminderAt;
    _repeat = todo?.repeat ?? const RepeatRule();
    _steps = todo == null ? <TodoStep>[] : [...todo.steps];
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _estimate.dispose();
    _step.dispose();
    super.dispose();
  }

  String _priorityLabel(TodoPriority priority, AppLocalizations l10n) => switch (priority) {
        TodoPriority.low => l10n.priorityLow,
        TodoPriority.normal => l10n.priorityNormal,
        TodoPriority.high => l10n.priorityHigh,
      };

  String _repeatLabel(RepeatFrequency freq, AppLocalizations l10n) => switch (freq) {
        RepeatFrequency.none => l10n.repeatNever,
        RepeatFrequency.daily => l10n.repeatDaily,
        RepeatFrequency.weekdays => l10n.repeatWeekdays,
        RepeatFrequency.weekly => l10n.repeatWeekly,
        RepeatFrequency.monthly => l10n.repeatMonthly,
        RepeatFrequency.yearly => l10n.repeatYearly,
        RepeatFrequency.custom => l10n.repeatCustom,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.watch<AppState>();

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 12,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.existing == null ? l10n.addTodo : l10n.editTodo,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: Icon(_isImportant ? Icons.star : Icons.star_border,
                      color: _isImportant ? Colors.amber : scheme.onSurfaceVariant),
                  tooltip: _isImportant ? l10n.unmarkImportant : l10n.markImportant,
                  onPressed: () => setState(() => _isImportant = !_isImportant),
                ),
                IconButton(
                  icon: Icon(_myDay ? Icons.wb_sunny : Icons.wb_sunny_outlined,
                      color: _myDay ? scheme.primary : scheme.onSurfaceVariant),
                  tooltip: _myDay ? l10n.removeFromMyDay : l10n.addToMyDay,
                  onPressed: () => setState(() => _myDay = !_myDay),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              autofocus: true,
              decoration: InputDecoration(labelText: l10n.titleLabel, border: InputBorder.none),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            TextField(
              controller: _note,
              maxLines: 3,
              decoration: InputDecoration(labelText: l10n.notesLabel, border: InputBorder.none),
            ),
            const Divider(),
            _infoTile(
              icon: Icons.calendar_today_outlined,
              label: _dueAt == null ? l10n.dueDateTime : _formatDateTime(_dueAt!, l10n),
              onTap: () => _pickDueDateTime(context),
              trailing: _dueAt == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _dueAt = null),
                    ),
            ),
            _infoTile(
              icon: Icons.alarm_outlined,
              label: _reminderAt == null ? l10n.setReminder : _formatDateTime(_reminderAt!, l10n),
              onTap: () => _pickReminder(context),
              trailing: _reminderAt == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _reminderAt = null),
                    ),
            ),
            _infoTile(
              icon: Icons.repeat,
              label: '${l10n.repeatLabel}: ${_repeatLabel(_repeat.frequency, l10n)}',
              onTap: () => _pickRepeat(context, l10n),
            ),
            _infoTile(
              icon: Icons.flag_outlined,
              label: '${l10n.priorityLabel}: ${_priorityLabel(_priority, l10n)}',
              onTap: () => _pickPriority(context, l10n),
            ),
            _infoTile(
              icon: Icons.folder_outlined,
              label: '${l10n.listLabel}: ${_listId.isEmpty ? l10n.smartTasks : state.listName(_listId)}',
              onTap: () => _pickList(context, state, l10n),
            ),
            const Divider(),
            // Steps
            Row(
              children: [
                Icon(Icons.checklist_outlined, size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Text(l10n.stepLabel, style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 8),
            ..._steps.map(
              (step) => CheckboxListTile(
                value: step.done,
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  step.title,
                  style: TextStyle(
                    decoration: step.done ? TextDecoration.lineThrough : null,
                    color: step.done ? scheme.onSurfaceVariant : scheme.onSurface,
                  ),
                ),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (_) => setState(() {
                  _steps = _steps.map((s) => s.id == step.id ? s.copyWith(done: !s.done) : s).toList();
                }),
                secondary: IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () => setState(() => _steps.removeWhere((s) => s.id == step.id)),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _step,
                    decoration: InputDecoration(hintText: l10n.stepHint, isDense: true),
                    onSubmitted: (_) => _addStep(),
                  ),
                ),
                IconButton(icon: const Icon(Icons.add), onPressed: _addStep),
              ],
            ),
            const Divider(),
            TextField(
              controller: _estimate,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: l10n.estimateLabel, border: InputBorder.none),
            ),
            const SizedBox(height: 12),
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

  void _addStep() {
    final text = _step.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _steps.add(TodoStep(id: _uuid.v4(), title: text));
      _step.clear();
    });
  }

  Widget _infoTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(icon, size: 20, color: scheme.onSurfaceVariant),
      title: Text(label, style: const TextStyle(fontSize: 14)),
      trailing: trailing,
      onTap: onTap,
    );
  }

  String _formatDateTime(DateTime dt, AppLocalizations l10n) {
    final time = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '${l10n.todayShort} $time';
    }
    return '${dt.month}/${dt.day} $time';
  }

  Future<void> _pickDueDateTime(BuildContext context) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _dueAt ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _dueAt?.hour ?? 9, minute: _dueAt?.minute ?? 0),
    );
    if (time == null || !context.mounted) return;
    setState(() {
      _dueAt = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  Future<void> _pickReminder(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final base = _dueAt ?? _reminderAt ?? DateTime.now();
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.setReminder, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _reminderChip(context, l10n.todayShort, base),
                  _reminderChip(context, '${l10n.minutesShort} 5', base.subtract(const Duration(minutes: 5))),
                  _reminderChip(context, '${l10n.minutesShort} 30', base.subtract(const Duration(minutes: 30))),
                  _reminderChip(context, '${l10n.todayShort} 9:00',
                      DateTime(base.year, base.month, base.day, 9, 0)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) setState(() => _reminderAt = picked);
  }

  Widget _reminderChip(BuildContext context, String label, DateTime value) => ActionChip(
        label: Text(label),
        onPressed: () => Navigator.pop(context, value),
      );

  Future<void> _pickRepeat(BuildContext context, AppLocalizations l10n) async {
    final customDays = await showModalBottomSheet<RepeatRule>(
      context: context,
      showDragHandle: true,
      builder: (context) => _RepeatPicker(current: _repeat, l10n: l10n),
    );
    if (customDays != null) setState(() => _repeat = customDays);
  }

  Future<void> _pickPriority(BuildContext context, AppLocalizations l10n) async {
    final picked = await showModalBottomSheet<TodoPriority>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: TodoPriority.values
              .map((p) => ListTile(
                    title: Text(_priorityLabel(p, l10n)),
                    leading: _priority == p
                        ? const Icon(Icons.check)
                        : const SizedBox(width: 24),
                    onTap: () => Navigator.pop(context, p),
                  ))
              .toList(),
        ),
      ),
    );
    if (picked != null) setState(() => _priority = picked);
  }

  Future<void> _pickList(BuildContext context, AppState state, AppLocalizations l10n) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(l10n.smartTasks),
              leading: _listId.isEmpty
                  ? const Icon(Icons.check)
                  : const SizedBox(width: 24),
              onTap: () => Navigator.pop(context, AppState.unassignedListId),
            ),
            ...state.sortedLists.map((list) => ListTile(
                  title: Text(list.name),
                  leading: _listId == list.id
                      ? const Icon(Icons.check)
                      : const SizedBox(width: 24),
                  onTap: () => Navigator.pop(context, list.id),
                )),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _listId = picked);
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
      category: existing?.category ?? TodoCategory.general,
      priority: _priority,
      isImportant: _isImportant,
      myDay: _myDay,
      dueAt: _dueAt,
      reminderAt: _reminderAt,
      repeat: _repeat,
      steps: _steps,
      listId: _listId,
      estimatedMinutes: minutes,
      createdAt: existing?.createdAt ?? DateTime.now(),
      done: existing?.done ?? false,
      completedAt: existing?.completedAt,
      loggedMinutes: existing?.loggedMinutes ?? 0,
      pluginId: existing?.pluginId,
      meta: existing?.meta ?? const <String, dynamic>{},
    );
    Navigator.pop(context, todo);
  }
}

/// Recurrence picker bottom sheet.
class _RepeatPicker extends StatefulWidget {
  const _RepeatPicker({required this.current, required this.l10n});

  final RepeatRule current;
  final AppLocalizations l10n;

  @override
  State<_RepeatPicker> createState() => _RepeatPickerState();
}

class _RepeatPickerState extends State<_RepeatPicker> {
  late RepeatFrequency _freq;
  late int _interval;
  late Set<int> _weekdays;

  @override
  void initState() {
    super.initState();
    _freq = widget.current.frequency;
    _interval = widget.current.interval;
    _weekdays = {...widget.current.weekdays};
  }

  String _label(RepeatFrequency f) => switch (f) {
        RepeatFrequency.none => widget.l10n.repeatNever,
        RepeatFrequency.daily => widget.l10n.repeatDaily,
        RepeatFrequency.weekdays => widget.l10n.repeatWeekdays,
        RepeatFrequency.weekly => widget.l10n.repeatWeekly,
        RepeatFrequency.monthly => widget.l10n.repeatMonthly,
        RepeatFrequency.yearly => widget.l10n.repeatYearly,
        RepeatFrequency.custom => widget.l10n.repeatCustom,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.l10n.repeatLabel, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            ...RepeatFrequency.values.map((f) => ListTile(
                  dense: true,
                  title: Text(_label(f)),
                  leading: _freq == f ? const Icon(Icons.check) : const SizedBox(width: 24),
                  onTap: () => setState(() => _freq = f),
                )),
            if (_freq == RepeatFrequency.custom) ...[
              const SizedBox(height: 8),
              Text(widget.l10n.repeatCustomDays, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: List.generate(7, (i) {
                  final wd = i + 1;
                  final selected = _weekdays.contains(wd);
                  return ChoiceChip(
                    label: Text(_weekdayShort(wd)),
                    selected: selected,
                    onSelected: (_) => setState(() {
                      if (selected) {
                        _weekdays.remove(wd);
                      } else {
                        _weekdays.add(wd);
                      }
                    }),
                  );
                }),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Text(widget.l10n.everyN(1), style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                const SizedBox(width: 12),
                SizedBox(
                  width: 60,
                  child: TextFormField(
                    initialValue: '$_interval',
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    onChanged: (v) => _interval = int.tryParse(v) ?? 1,
                    decoration: const InputDecoration(isDense: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: Text(widget.l10n.cancel)),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => Navigator.pop(
                    context,
                    RepeatRule(frequency: _freq, interval: _interval, weekdays: _weekdays),
                  ),
                  child: Text(widget.l10n.save),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _weekdayShort(int wd) => switch (wd) {
        1 => 'M', 2 => 'T', 3 => 'W', 4 => 'T', 5 => 'F', 6 => 'S', 7 => 'S', _ => '',
      };
}
