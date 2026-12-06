import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';

/// Plugin market: installed plugins, file import and npm-style install.
class PluginScreen extends StatefulWidget {
  const PluginScreen({super.key});

  @override
  State<PluginScreen> createState() => _PluginScreenState();
}

class _PluginScreenState extends State<PluginScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final TextEditingController _spec = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _spec.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.pluginsTitle),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: l10n.installedTab),
            Tab(text: l10n.marketTab),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _installedView(context, state, l10n),
          _marketView(context, state, l10n),
        ],
      ),
    );
  }

  Widget _installedView(BuildContext context, AppState state, AppLocalizations l10n) {
    if (state.plugins.isEmpty) {
      return Center(child: Text(l10n.noInstalledPlugins));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      children: [
        ...state.plugins.map(
          (record) => _PluginCard(
            record: record,
            locale: l10n.localeName,
            onToggle: () => state.togglePlugin(record.manifest.id),
            // Built-ins can be toggled but never uninstalled; the button is
            // rendered disabled (grey) for them.
            onUninstall: !record.builtin && record.source == 'installed'
                ? () => state.uninstallPlugin(record)
                : null,
            builtin: record.builtin,
          ),
        ),
      ],
    );
  }

  Widget _marketView(BuildContext context, AppState state, AppLocalizations l10n) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
      children: [
        TextField(
          controller: _spec,
          decoration: InputDecoration(
            hintText: l10n.npmHint,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _busy
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(icon: const Icon(Icons.download), onPressed: () => _installFromNpm(context)),
          ),
        ),
        const SizedBox(height: 8),
        Text(l10n.importHint, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _importFile(context),
          icon: const Icon(Icons.folder_open),
          label: Text(l10n.importPlugin),
        ),
      ],
    );
  }

  Future<void> _installFromNpm(BuildContext context) async {
    final spec = _spec.text.trim();
    if (spec.isEmpty || _busy) return;
    final l10n = AppLocalizations.of(context);
    final appState = context.read<AppState>();
    setState(() => _busy = true);
    try {
      final record = await appState.pluginManager.installFromNpm(spec);
      await appState.installPlugin(record);
      if (context.mounted) _toast(context, l10n.installSuccess);
    } catch (_) {
      if (context.mounted) _toast(context, l10n.installFailure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFile(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final appState = context.read<AppState>();
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['js', 'zip', 'tgz'],
    );
    if (result == null || result.files.single.path == null) return;
    final path = result.files.single.path!;
    setState(() => _busy = true);
    try {
      final manager = appState.pluginManager;
      final record = path.toLowerCase().endsWith('.js')
          ? await manager.installJsFile(path)
          : await manager.installArchive(path);
      await appState.installPlugin(record);
      if (context.mounted) _toast(context, l10n.installSuccess);
    } catch (_) {
      if (context.mounted) _toast(context, l10n.installFailure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _PluginCard extends StatelessWidget {
  const _PluginCard({
    required this.record,
    required this.locale,
    required this.onToggle,
    required this.onUninstall,
    this.builtin = false,
  });

  final PluginRecord record;
  final String locale;
  final VoidCallback onToggle;
  final VoidCallback? onUninstall;
  final bool builtin;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final manifest = record.manifest;
    // Counts reflect live runtime contributions, not just the static manifest,
    // so a plugin that changes its contributions stays truthfully represented.
    final counts = context.read<AppState>().contributionCounts(record);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: record.enabled ? scheme.outline : scheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(manifest.name.get(locale),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              Switch(value: record.enabled, onChanged: (_) => onToggle()),
            ],
          ),
          const SizedBox(height: 4),
          Text(manifest.description.get(locale),
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              _tag('${l10n.pluginVersion} ${manifest.version}'),
              if (builtin) _tag(l10n.builtin),
              _tag('${counts.$1} ${l10n.contributionGoals}'),
              _tag('${counts.$2} ${l10n.contributionActions}'),
              _tag('${counts.$3} ${l10n.contributionCards}'),
              _tag(record.source),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: builtin
                ? Tooltip(
                    message: l10n.builtinNoUninstall,
                    child: TextButton.icon(
                      onPressed: null, // greyed-out uninstall for built-ins
                      icon: const Icon(Icons.delete_outline, size: 16),
                      label: Text(l10n.uninstall),
                    ),
                  )
                : (onUninstall != null
                    ? TextButton.icon(
                        onPressed: onUninstall,
                        icon: const Icon(Icons.delete_outline, size: 16),
                        label: Text(l10n.uninstall),
                      )
                    : const SizedBox.shrink()),
          ),
        ],
      ),
    );
  }

  Widget _tag(String text) {
    return Builder(
      builder: (context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text, style: const TextStyle(fontSize: 10)),
      ),
    );
  }
}
