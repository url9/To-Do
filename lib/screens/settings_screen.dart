import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/providers/app_state.dart';

/// Appearance, general behaviour, smart lists, notifications, language, data
/// and about screen.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = context.watch<AppState>();

    return Scaffold(
      appBar: AppBar(title: Text(l10n.navSettings)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          children: [
            _Section(title: l10n.appearance, children: [
              SegmentedButton<ThemeMode>(
                segments: [
                  ButtonSegment(value: ThemeMode.system, icon: const Icon(Icons.brightness_auto), label: Text(l10n.themeSystem)),
                  ButtonSegment(value: ThemeMode.light, icon: const Icon(Icons.light_mode), label: Text(l10n.themeLight)),
                  ButtonSegment(value: ThemeMode.dark, icon: const Icon(Icons.dark_mode), label: Text(l10n.themeDark)),
                ],
                selected: <ThemeMode>{state.themeMode},
                onSelectionChanged: (value) => state.setThemeMode(value.first),
              ),
            ]),
            const SizedBox(height: 20),

            _Section(title: l10n.settingsGeneral, children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.confirmBeforeDelete),
                value: state.confirmBeforeDelete,
                onChanged: (v) => state.setConfirmBeforeDelete(v),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.weekStartsOn),
                subtitle: Text(state.weekStartsOnMonday ? l10n.weekMonday : l10n.weekSunday),
                trailing: DropdownButton<bool>(
                  value: state.weekStartsOnMonday,
                  items: [
                    DropdownMenuItem(value: true, child: Text(l10n.weekMonday)),
                    DropdownMenuItem(value: false, child: Text(l10n.weekSunday)),
                  ],
                  onChanged: (v) => state.setWeekStartsOnMonday(v ?? true),
                ),
              ),
            ]),
            const SizedBox(height: 20),

            _Section(title: l10n.settingsSmartLists, children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.showEmptySmartLists),
                value: state.showEmptySmartLists,
                onChanged: (v) => state.setShowEmptySmartLists(v),
              ),
            ]),
            const SizedBox(height: 20),

            _Section(title: l10n.settingsNotifications, children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.notificationsEnabled),
                value: state.notificationsEnabled,
                onChanged: (v) => state.setNotificationsEnabled(v),
              ),
            ]),
            const SizedBox(height: 20),

            _Section(title: l10n.language, children: [
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'zh', label: Text('简体中文')),
                  ButtonSegment(value: 'en', label: const Text('English')),
                ],
                selected: <String>{state.locale.languageCode},
                onSelectionChanged: (value) => state.setLocale(Locale(value.first)),
              ),
            ]),
            const SizedBox(height: 20),

            _Section(title: l10n.data, children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.upload_file),
                title: Text(l10n.exportData),
                onTap: () => state.exportData(),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.download),
                title: Text(l10n.importData),
                onTap: () async {
                  final data = await state.importData();
                  if (data != null) await state.replaceData(data);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_forever),
                title: Text(l10n.clearData),
                onTap: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(l10n.clearData),
                      content: Text(l10n.clearConfirm),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
                        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(l10n.delete)),
                      ],
                    ),
                  );
                  if (confirmed == true) await state.clearAll();
                },
              ),
            ]),
            const SizedBox(height: 20),

            _Section(title: l10n.about, children: [
              Text(l10n.aboutText, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant, height: 1.5)),
              const SizedBox(height: 12),
              const _VersionText(),
              Text('${l10n.repository}: github.com/url9/To-Do', style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 10),
              Text(l10n.ohosPlaceholderHint, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Reads the version from the APK/build metadata instead of hard-coding it.
class _VersionText extends StatelessWidget {
  const _VersionText();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snapshot) {
        final version = snapshot.data?.version ?? '';
        return Text(
          version.isEmpty ? l10n.version : '${l10n.version}: $version',
          style: const TextStyle(fontSize: 12),
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title.toUpperCase(),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: scheme.onSurfaceVariant)),
        const SizedBox(height: 10),
        ...children,
      ],
    );
  }
}
