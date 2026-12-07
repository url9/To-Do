import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/plugin_icons.dart';

/// A host-rendered form driven entirely by a plugin-supplied definition.
///
/// The definition is a JSON map:
///   { title, submitLabel,
///     fields: [ { id, label, type, value, required?, options? } ] }
///
/// Supported types: text, textarea, number, time ("HH:MM"), date
/// ("YYYY-MM-DD"), enum (ChoiceChips over value/label options), weekday
/// (chips 1..7, 1 = Monday), icon (a fixed host icon grid) and secret (a
/// password field whose value is written straight to the platform keystore
/// and never returned to the plugin).
///
/// The sheet never interprets field semantics — it only collects values keyed
/// by field id and hands them back to the plugin's save handler. That keeps the
/// host generic: category names, goals and habits live in the plugin, not here.
class PluginFormSheet extends StatefulWidget {
  const PluginFormSheet({super.key, required this.definition, this.pluginId = ''});

  final Map<String, dynamic> definition;

  /// Owning plugin id, used to scope `secret` fields to the right keystore
  /// namespace. Empty means the form may not write secrets (they are dropped).
  final String pluginId;

  @override
  State<PluginFormSheet> createState() => _PluginFormSheetState();
}

class _PluginFormSheetState extends State<PluginFormSheet> {
  final Map<String, dynamic> _values = <String, dynamic>{};
  bool _submitted = false;

  List<Map<String, dynamic>> get _fields =>
      (widget.definition['fields'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  @override
  void initState() {
    super.initState();
    for (final field in _fields) {
      final id = field['id'] as String?;
      if (id == null) continue;
      _values[id] = _decode(field['type'] as String?, field['value']);
    }
  }

  /// Bridge/JSON values arrive as a list for weekday and a map for enum
  /// options; normalize only the value types we hand back to the plugin.
  dynamic _decode(String? type, dynamic raw) => switch (type) {
        'weekday' => (raw is List ? raw : const <dynamic>[])
            .map((e) => (e as num?)?.toInt() ?? 0)
            .where((n) => n >= 1 && n <= 7)
            .toList(),
        'number' => raw is num ? raw : (raw is String ? num.tryParse(raw) : null),
        // Secrets are never prefilled or echoed back from the plugin.
        'secret' => '',
        _ => raw,
      };

  bool _isMissing(Map<String, dynamic> field) {
    if (field['required'] != true) return false;
    final id = field['id'] as String?;
    if (id == null) return true;
    final value = _values[id];
    if (value == null) return true;
    if (value is String) return value.trim().isEmpty;
    if (value is List) return value.isEmpty;
    return false;
  }

  Future<void> _submit() async {
    setState(() => _submitted = true);
    if (_fields.any(_isMissing)) return;

    final result = <String, dynamic>{};
    AppState? state;
    if (widget.pluginId.isNotEmpty) {
      state = context.read<AppState>();
    }
    for (final field in _fields) {
      final id = field['id'] as String?;
      if (id == null) continue;
      final type = field['type'] as String?;
      final value = _values[id];
      if (type == 'secret') {
        final text = value is String ? value.trim() : '';
        // Write straight to the keystore; drop the plaintext from the values
        // handed to the plugin so it can never reach storage or export.
        if (text.isNotEmpty && state != null) {
          await state.setPluginSecret(widget.pluginId, id, text);
        }
        continue;
      }
      result[id] = value;
    }
    if (!mounted) return;
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final hasError = _submitted && _fields.any(_isMissing);
    final title = widget.definition['title'] as String? ?? '';
    final submitLabel = widget.definition['submitLabel'] as String? ?? l10n.save;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 8,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title.isNotEmpty)
              Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            for (final field in _fields) ...[
              _Field(
                field: field,
                value: _values[field['id'] as String? ?? ''],
                missing: _submitted && _isMissing(field),
                onChanged: (value) {
                  final id = field['id'] as String?;
                  if (id != null) setState(() => _values[id] = value);
                },
              ),
              const SizedBox(height: 10),
            ],
            if (hasError)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  l10n.formInvalid,
                  style: TextStyle(color: scheme.error, fontSize: 12),
                ),
              ),
            FilledButton(
              onPressed: _submit,
              child: Text(submitLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.field,
    required this.value,
    required this.missing,
    required this.onChanged,
  });

  final Map<String, dynamic> field;
  final dynamic value;
  final bool missing;
  final ValueChanged<dynamic> onChanged;

  String get _label => field['label'] as String? ?? (field['id'] as String? ?? '');

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final type = field['type'] as String? ?? 'text';
    final id = field['id'] as String? ?? '';

    Widget body = switch (type) {
      'textarea' => TextFormField(
          key: ValueKey(id),
          initialValue: value as String? ?? '',
          maxLines: 3,
          decoration: InputDecoration(
            labelText: _label + (field['required'] == true ? ' *' : ''),
            border: const OutlineInputBorder(),
          ),
          onChanged: onChanged,
        ),
      'number' => TextFormField(
          key: ValueKey(id),
          initialValue: value == null ? '' : '$value',
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.allow(RegExp(r'-?\d*\.?\d*')),
          ],
          decoration: InputDecoration(
            labelText: _label + (field['required'] == true ? ' *' : ''),
            border: const OutlineInputBorder(),
          ),
          onChanged: (v) => onChanged(num.tryParse(v)),
        ),
      'time' => _PickField(
          label: _label + (field['required'] == true ? ' *' : ''),
          text: value as String? ?? '',
          icon: Icons.schedule,
          onTap: () async {
            final parts = (value as String? ?? '').split(':');
            final now = DateTime.now();
            final initial = TimeOfDay(
              hour: int.tryParse(parts.isEmpty ? '' : parts[0]) ?? now.hour,
              minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? now.minute) : now.minute,
            );
            final picked = await showTimePicker(context: context, initialTime: initial);
            if (picked != null) {
              onChanged('${picked.hour.toString().padLeft(2, '0')}:'
                  '${picked.minute.toString().padLeft(2, '0')}');
            }
          },
        ),
      'date' => _PickField(
          label: _label + (field['required'] == true ? ' *' : ''),
          text: value as String? ?? '',
          icon: Icons.calendar_today_outlined,
          onTap: () async {
            final now = DateTime.now();
            final initial = DateTime.tryParse(value as String? ?? '') ?? now;
            final picked = await showDatePicker(
              context: context,
              initialDate: initial,
              firstDate: DateTime(now.year - 5),
              lastDate: DateTime(now.year + 10),
            );
            if (picked != null) {
              onChanged('${picked.year.toString().padLeft(4, '0')}-'
                  '${picked.month.toString().padLeft(2, '0')}-'
                  '${picked.day.toString().padLeft(2, '0')}');
            }
          },
        ),
      'enum' => _EnumField(field: field, value: value, onChanged: onChanged),
      'weekday' => _WeekdayField(
          value: value is List ? List<int>.from(value.cast<int>()) : const <int>[],
          onChanged: onChanged),
      'icon' => _IconField(value: value as String?, onChanged: onChanged),
      // Password-style input. The value is written to the keystore and never
      // returned in the submitted values (see _submit).
      'secret' => TextFormField(
          key: ValueKey(id),
          initialValue: '',
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: _label + (field['required'] == true ? ' *' : ''),
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.lock_outline, size: 18),
          ),
          onChanged: onChanged,
        ),
      _ => TextFormField(
          key: ValueKey(id),
          initialValue: value as String? ?? '',
          decoration: InputDecoration(
            labelText: _label + (field['required'] == true ? ' *' : ''),
            border: const OutlineInputBorder(),
          ),
          onChanged: onChanged,
        ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        body,
        if (missing)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4),
            child: Text(l10n.fieldRequired,
                style: TextStyle(color: scheme.error, fontSize: 11)),
          ),
      ],
    );
  }
}

class _PickField extends StatelessWidget {
  const _PickField({
    required this.label,
    required this.text,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String text;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(text.isEmpty ? label : text),
    );
  }
}

class _EnumField extends StatelessWidget {
  const _EnumField({
    required this.field,
    required this.value,
    required this.onChanged,
  });

  final Map<String, dynamic> field;
  final dynamic value;
  final ValueChanged<dynamic> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = (field['options'] as List? ?? const <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    return Wrap(
      spacing: 8,
      children: [
        for (final option in options)
          ChoiceChip(
            label: Text('${option['label'] ?? option['value'] ?? ''}'),
            selected: option['value'] == value,
            onSelected: (_) => onChanged(option['value']),
          ),
      ],
    );
  }
}

class _WeekdayField extends StatelessWidget {
  const _WeekdayField({required this.value, required this.onChanged});

  final List<int> value;
  final ValueChanged<dynamic> onChanged;

  static const List<String> _labels = <String>['一', '二', '三', '四', '五', '六', '日'];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      children: [
        for (var i = 1; i <= 7; i++)
          FilterChip(
            label: Text(_labels[i - 1]),
            selected: value.contains(i),
            onSelected: (selected) {
              final next = List<int>.from(value);
              if (selected) {
                if (!next.contains(i)) next.add(i);
              } else {
                next.remove(i);
              }
              next.sort();
              onChanged(next);
            },
          ),
      ],
    );
  }
}

class _IconField extends StatelessWidget {
  const _IconField({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<dynamic> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final name in kPluginIconNames)
          InkWell(
            onTap: () => onChanged(name),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: name == value ? scheme.primaryContainer : Colors.transparent,
                border: Border.all(
                  color: name == value ? scheme.primary : scheme.outlineVariant,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(pluginIcon(name), size: 22),
            ),
          ),
      ],
    );
  }
}
