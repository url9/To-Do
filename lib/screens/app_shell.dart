import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/screens/plugin_screen.dart';
import 'package:todo/screens/plugin_tab_screen.dart';
import 'package:todo/screens/settings_screen.dart';
import 'package:todo/screens/today_screen.dart';
import 'package:todo/screens/todo_screen.dart';

/// Bottom-navigation shell. The core app has four fixed destinations; enabled
/// plugins may contribute extra tabs, which are appended dynamically.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  IconData _pluginIcon(String name) => switch (name) {
        'auto_graph' => Icons.auto_graph,
        'today' => Icons.today,
        'checklist' => Icons.checklist,
        'school' => Icons.school,
        'fitness_center' => Icons.fitness_center,
        'code' => Icons.code,
        'bolt' => Icons.bolt,
        'book' => Icons.book,
        'translate' => Icons.translate,
        _ => Icons.extension,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = context.watch<AppState>();

    final pluginTabs = <PluginTab>[
      for (final plugin in state.enabledPlugins) ...plugin.manifest.tabs,
    ];

    final labels = <String>[
      l10n.navToday,
      l10n.navTodos,
      l10n.navPlugins,
      l10n.navSettings,
      for (final tab in pluginTabs) tab.title.get(l10n.localeName),
    ];
    final icons = <IconData>[
      Icons.today,
      Icons.checklist,
      Icons.extension,
      Icons.settings,
      for (final tab in pluginTabs) _pluginIcon(tab.icon),
    ];
    final pages = <Widget>[
      const TodayScreen(),
      const TodoScreen(),
      const PluginScreen(),
      const SettingsScreen(),
      for (final tab in pluginTabs) PluginTabScreen(tab: tab),
    ];

    // Clamp the selected index when plugins change and tabs disappear.
    final selected = _index.clamp(0, pages.length - 1);

    return Scaffold(
      // Pages own their own AppBar; keep the body free of a second top inset
      // and let the bottom SafeArea cover the system gesture bar.
      body: SafeArea(
        top: false,
        left: false,
        right: false,
        child: IndexedStack(index: selected, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (index) => setState(() => _index = index),
        destinations: [
          for (var i = 0; i < labels.length; i++)
            NavigationDestination(icon: Icon(icons[i]), label: labels[i]),
        ],
      ),
    );
  }
}
