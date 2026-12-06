import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';
import 'package:todo/widgets/pull_down_tray.dart';
import 'package:todo/widgets/quick_action_tray.dart';

/// Covers the built-in Quick Actions plugin (API v2), the pull-down damping /
/// threshold contract, and the plugin-enabled gate over the whole capability.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppState state;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    state = AppState(storage: StorageService(), pluginManager: PluginManager());
    await state.load();
  });

  group('built-in Quick Actions plugin', () {
    test('is loaded on startup, enabled by default, cannot be uninstalled', () async {
      final plugins = state.plugins.where((p) => p.manifest.id == 'builtin.quickActions').toList();
      expect(plugins, hasLength(1));
      final qa = plugins.single;
      expect(qa.builtin, isTrue);
      expect(qa.source, 'builtin');
      expect(qa.enabled, isTrue, reason: 'quick actions default to on');
      expect(qa.manifest.name.get('zh'), '快捷操作');
      await state.uninstallPlugin(qa);
      expect(state.plugins.any((p) => p.manifest.id == 'builtin.quickActions'), isTrue);
    });

    test('contributes handler-based quick actions through the normal manifest path', () {
      final qa = state.plugins.firstWhere((p) => p.manifest.id == 'builtin.quickActions');
      expect(qa.manifest.actions.length, greaterThanOrEqualTo(6));
      expect(qa.manifest.actions.every((a) => a.isHandler), isTrue);
      expect(qa.manifest.actions.firstWhere((a) => a.id == 'new-task').handler, 'newTask');
    });

    test('toggling the plugin on/off gates enabledQuickActions', () async {
      expect(state.enabledQuickActions.isNotEmpty, isTrue);
      await state.togglePlugin('builtin.quickActions');
      expect(state.enabledQuickActions, isEmpty, reason: 'disabled -> no actions -> no pull-down');
      await state.togglePlugin('builtin.quickActions');
      expect(state.enabledQuickActions.isNotEmpty, isTrue);
    });

    test('built-in plugin versions follow semver independently of the API version', () {
      final qa = state.plugins.firstWhere((p) => p.manifest.id == 'builtin.quickActions');
      // v1.1.0 added dynamic contributions; stats/network stayed at 1.0.0.
      expect(qa.manifest.version, '1.1.0');
      final stats = state.plugins.firstWhere((p) => p.manifest.id == 'builtin.stats');
      expect(stats.manifest.version, '1.0.0');
    });

    test('pull-down gate follows the built-in plugin alone, not other plugins\' actions', () async {
      expect(state.quickActionsTrayEnabled, isTrue);
      // Simulate another enabled plugin contributing quick actions, as a
      // third-party plugin (e.g. a habit plan) does in the wild.
      final extra = PluginRecord(
        manifest: PluginManifest(
          id: 'thirdparty.habits',
          name: const LocalizedText(en: 'Habits', zh: '习惯'),
          version: '3.0.0',
          description: const LocalizedText(en: '', zh: ''),
          main: 'index.js',
          author: 'third-party',
          actions: [
            PluginAction(
              id: 'stretch',
              title: const LocalizedText(en: 'Stretch', zh: '拉伸'),
              category: 'general',
              estimatedMinutes: 15,
            ),
          ],
        ),
        source: 'installed',
        files: const <String, String>{},
      );
      await state.installPlugin(extra);
      await state.togglePlugin('builtin.quickActions');
      // Other plugins still contribute actions, but the capability is owned
      // by the built-in switch: turning it off must disable pull-down.
      expect(state.enabledQuickActions.isNotEmpty, isTrue, reason: 'third-party actions still present');
      expect(state.quickActionsTrayEnabled, isFalse, reason: 'gate is off despite other actions');
      await state.togglePlugin('builtin.quickActions');
      expect(state.quickActionsTrayEnabled, isTrue);
    });

    test('statistics stays off by default (independent default policy)', () {
      final stats = state.plugins.firstWhere((p) => p.manifest.id == 'builtin.stats');
      expect(stats.enabled, isFalse);
    });
  });

  group('API v3 surface', () {
    // Bridge version and namespace declarations are validated centrally in
    // test/bridge_contract_test.dart against assets/bridge/protocol.json.

    test('quick-actions plugin uses only public v3 namespace API', () {
      final js = File('assets/plugins/quick-actions/index.js').readAsStringSync();
      expect(js, contains("require('todo')"));
      expect(js, contains('nav.openCompose()'));
      expect(js, contains('nav.openSmartList('));
      expect(js, contains('stats.logMinutes('));
      expect(js, contains('plugins.all()'));
      expect(js, contains('plugins.toggle('));
      // No legacy flat API (calls must be namespaced, not on the bridge root).
      expect(js, isNot(contains("require('todo').openCompose()")));
      expect(js, isNot(contains('todo.togglePlugin(')));
    });

    test('snapshot exposes quickActions with pluginId', () {
      final snap = state.pluginSnapshot();
      expect(snap.containsKey('quickActions'), isTrue);
      final rows = snap['quickActions'] as List;
      expect(rows.isNotEmpty, isTrue);
      expect((rows.first as Map)['pluginId'], 'builtin.quickActions');
      expect((rows.first as Map)['handler'], isNotEmpty);
    });

    test('openCompose intent emits a compose NavTarget', () async {
      final events = <NavTarget>[];
      final sub = state.navRequests.listen(events.add);
      expect(
        await state.applyIntent('openCompose', <String, dynamic>{'listId': '', 'preset': 'myDay'}),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      expect(events.single.kind, 'compose');
      expect(events.single.value, '|myDay');
      await sub.cancel();
    });
  });

  group('pull-down damping & threshold', () {
    test('extent grows monotonically, is damped and clamped to maxExtent', () {
      const max = 320.0;
      double prev = -1;
      for (final raw in <double>[0, 20, 60, 120, 240, 480, 1000]) {
        final e = PullDownTray.dampedExtent(raw, max);
        expect(e, greaterThanOrEqualTo(prev), reason: 'monotonic at raw=$raw');
        expect(e, lessThanOrEqualTo(max));
        prev = e;
      }
      // Damping: doubling a small drag yields less than double the extent.
      final a = PullDownTray.dampedExtent(50, max);
      final b = PullDownTray.dampedExtent(100, max);
      expect(b - a, lessThan(a), reason: 'resistance increases with pull');
    });

    test('expands only past the threshold, else snaps back', () {
      const max = 320.0;
      const t = 0.45;
      expect(PullDownTray.shouldExpand(max * 0.4, max, t), isFalse);
      expect(PullDownTray.shouldExpand(max * 0.44, max, t), isFalse);
      expect(PullDownTray.shouldExpand(max * 0.45, max, t), isTrue);
      expect(PullDownTray.shouldExpand(max * 0.9, max, t), isTrue);
    });

    test('expanded tray collapses on a real upward swipe, not a jitter', () {
      // Fully expanded: a decisive upward swipe closes it.
      expect(PullDownTray.shouldCollapse(1.0, -60), isTrue);
      // Small jitter while tapping an action keeps it expanded.
      expect(PullDownTray.shouldCollapse(1.0, -12), isFalse);
      // Downward dragging never collapses.
      expect(PullDownTray.shouldCollapse(1.0, 40), isFalse);
      // Not expanded yet: swiping up does nothing special.
      expect(PullDownTray.shouldCollapse(0.5, -200), isFalse);
    });
  });

  group('tray widget', () {
    Widget pumpApp() => ChangeNotifierProvider<AppState>.value(
          value: state,
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(body: QuickActionTray(onAction: () {})),
          ),
        );

    testWidgets('renders contributed actions by default', (tester) async {
      await tester.pumpWidget(pumpApp());
      await tester.pumpAndSettle();
      expect(find.text('快捷操作'), findsOneWidget);
      expect(find.text('新建任务'), findsOneWidget);
      expect(find.text('专注 25 分钟'), findsOneWidget);
    });

    testWidgets('renders empty hint after plugin disabled', (tester) async {
      await state.togglePlugin('builtin.quickActions');
      await tester.pumpWidget(pumpApp());
      await tester.pumpAndSettle();
      expect(find.text('暂无快捷操作'), findsOneWidget);
      expect(find.text('新建任务'), findsNothing);
    });
  });
}
