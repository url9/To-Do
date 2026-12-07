import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/screens/home_screen.dart';
import 'package:todo/screens/plugin_screen.dart';
import 'package:todo/screens/plugin_tab_screen.dart';
import 'package:todo/screens/settings_screen.dart';
import 'package:todo/screens/storage_screen.dart';
import 'package:todo/screens/task_list_screen.dart';

/// Bottom-navigation shell. The core app has three fixed destinations —
/// Home, Plugins and Settings — plus any tabs contributed by enabled plugins.
/// The Home tab owns a nested navigator that pushes task lists from the right.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  StreamSubscription<NavTarget>? _navSub;
  StreamSubscription<PluginNotification>? _notifySub;

  @override
  void initState() {
    super.initState();
    // Navigation requests (from plugins or the home screen) are handled at the
    // shell so any tab can push a task page onto the home navigator.
    _navSub = context.read<AppState>().navRequests.listen(_onNavTarget);
    // Plugin notifications (API 3.4) are presented non-modally here.
    _notifySub = context.read<AppState>().notifications.listen(_onPluginNotification);
  }

  @override
  void dispose() {
    _navSub?.cancel();
    _notifySub?.cancel();
    super.dispose();
  }

  void _onPluginNotification(PluginNotification notification) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (notification.clear) {
      messenger.hideCurrentSnackBar();
      return;
    }
    final progress = notification.progress;
    final suffix = progress == null
        ? ''
        : ' (${progress['done'] ?? 0}/${progress['total'] ?? 0})';
    final text = notification.title.isEmpty
        ? '${notification.body}$suffix'
        : '${notification.title}: ${notification.body}$suffix';
    messenger.showSnackBar(SnackBar(
      content: Text(text),
      duration: const Duration(seconds: 4),
    ));
  }

  void _onNavTarget(NavTarget target) {
    if (!mounted) return;
    if (target.kind == 'storage') {
      // The Storage Module entry lives in Settings; open the management page
      // on top of the shell without disturbing the current tab.
      Navigator.of(context).push(_pageRoute(const StorageScreen()));
      return;
    }
    setState(() => _index = 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(_pageRoute(TaskListScreen(target: target)));
    });
  }

  Route<void> _pageRoute(Widget page) => PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) => SlideTransition(
          position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOut),
          ),
          child: page,
        ),
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 220),
      );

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
      for (final plugin in state.enabledPlugins) ...state.tabsFor(plugin),
    ];

    final labels = <String>[
      l10n.navHome,
      l10n.navPlugins,
      l10n.navSettings,
      for (final tab in pluginTabs) tab.title.get(l10n.localeName),
    ];
    final icons = <IconData>[
      Icons.home,
      Icons.extension,
      Icons.settings,
      for (final tab in pluginTabs) _pluginIcon(tab.icon),
    ];
    final pages = <Widget>[
      const HomeScreen(),
      const PluginScreen(),
      const SettingsScreen(),
      for (final tab in pluginTabs) PluginTabScreen(tab: tab),
    ];

    final selected = _index.clamp(0, pages.length - 1);

    return Scaffold(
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
