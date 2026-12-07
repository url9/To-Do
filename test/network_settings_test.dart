import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/screens/settings_screen.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';
import 'package:todo/theme/app_theme.dart';

/// The allow-list editor is contributed by the Network Module: it must be
/// absent while the module is off and appear as soon as it is turned on.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppState state;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    state = AppState(storage: StorageService(), pluginManager: PluginManager());
    await state.load();
  });

  Widget pumpApp() => ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          theme: AppTheme.build(Brightness.light),
          darkTheme: AppTheme.build(Brightness.dark),
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const SettingsScreen(),
        ),
      );

  testWidgets('allow-list section is hidden while Network Module is off', (tester) async {
    expect(state.networkModuleEnabled, isFalse);
    await tester.pumpWidget(pumpApp());
    await tester.pumpAndSettle();

    expect(find.text('域名白名单'), findsNothing);
    expect(find.text('未设置白名单（允许所有 HTTPS 域名）'), findsNothing);
  });

  testWidgets('enabling Network Module reveals the allow-list editor', (tester) async {
    // The Storage Module contributes a Settings entry above this section, so
    // use a tall viewport to keep the allow-list within the visible viewport.
    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(pumpApp());
    await tester.pumpAndSettle();

    await state.togglePlugin(AppState.networkModuleId);
    await tester.pumpAndSettle();

    expect(find.text('域名白名单'), findsOneWidget);
    expect(find.text('未设置白名单（允许所有 HTTPS 域名）'), findsOneWidget);
  });

  testWidgets('adding a host validates, persists, and can be removed', (tester) async {
    // Make the viewport tall enough that the whole settings list is visible,
    // so taps land without scrolling (the page has several Scrollables).
    await tester.binding.setSurfaceSize(const Size(1000, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await state.togglePlugin(AppState.networkModuleId);
    await tester.pumpWidget(pumpApp());
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    await tester.enterText(field, ' api.example.com ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加域名'));
    await tester.pumpAndSettle();

    expect(state.httpAllowedHosts, <String>['api.example.com']);
    expect(find.text('api.example.com'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);

    // Duplicate is rejected with a visible error.
    await tester.enterText(field, 'api.example.com');
    await tester.tap(find.text('添加域名'));
    await tester.pumpAndSettle();
    expect(state.httpAllowedHosts, <String>['api.example.com']);
    expect(find.text('该域名已在白名单中'), findsOneWidget);

    // Remove restores the empty state.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(state.httpAllowedHosts, isEmpty);
    expect(find.text('未设置白名单（允许所有 HTTPS 域名）'), findsOneWidget);
  });
}
