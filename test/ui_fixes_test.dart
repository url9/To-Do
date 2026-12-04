import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/screens/home_screen.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';
import 'package:todo/theme/app_theme.dart';

/// Regression tests for three UI bugs:
///  1. selected chip had black text on a black background
///  2. custom-list long-press menu disappeared after the home merge
///  3. the "+" FAB menu unfolded downward instead of upward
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
          home: const HomeScreen(),
        ),
      );

  group('bug 1 - selected chip label color', () {
    test('resolves to white-on-black in light theme, black-on-white in dark', () {
      for (final entry in <MapEntry<String, Brightness>>{
        const MapEntry('light', Brightness.light),
        const MapEntry('dark', Brightness.dark),
      }) {
        final scheme = AppTheme.scheme(entry.value);
        final chipTheme = AppTheme.build(entry.value).chipTheme;
        final labelColor = chipTheme.labelStyle!.color!;
        final selectedColor = chipTheme.selectedColor!;
        // The color is a WidgetStateColor that inverts with selection.
        final stateColor = labelColor as WidgetStateColor;
        final selectedLabel = stateColor.resolve(<WidgetState>{WidgetState.selected});
        final unselectedLabel = stateColor.resolve(<WidgetState>{});
        expect(unselectedLabel, scheme.onSurface, reason: '${entry.key}: idle label stays normal');
        // Selected label must contrast with the selected background.
        expect(selectedLabel != selectedColor, isTrue,
            reason: '${entry.key}: selected text must differ from its background');
        expect(selectedLabel, entry.value == Brightness.light ? Colors.white : Colors.black);
      }
    });
  });

  group('bug 2 - custom list long-press', () {
    testWidgets('long-pressing a custom list opens rename/duplicate/delete menu', (tester) async {
      await state.addList('Work');
      await tester.pumpWidget(pumpApp());
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Work'));
      await tester.pumpAndSettle();

      expect(find.text('重命名'), findsOneWidget);
      expect(find.text('复制清单'), findsOneWidget);
      expect(find.text('删除清单'), findsWidgets);
    });
  });

  group('bug 3 - FAB menu direction', () {
    testWidgets('menu items unfold above the FAB', (tester) async {
      await tester.pumpWidget(pumpApp());
      await tester.pumpAndSettle();

      final fabFinder = find.byType(FloatingActionButton);
      expect(fabFinder, findsOneWidget);
      await tester.tap(fabFinder);
      await tester.pumpAndSettle();

      expect(find.text('新建清单'), findsOneWidget);
      expect(find.text('创建组'), findsOneWidget);

      final fabCenter = tester.getCenter(fabFinder);
      final firstItemCenter = tester.getCenter(find.text('新建清单'));
      final secondItemCenter = tester.getCenter(find.text('创建组'));
      // Both menu actions must sit above (smaller y) the FAB.
      expect(firstItemCenter.dy < fabCenter.dy, isTrue, reason: 'first item is above the FAB');
      expect(secondItemCenter.dy < fabCenter.dy, isTrue, reason: 'second item is above the FAB');
    });
  });
}
