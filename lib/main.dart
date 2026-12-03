import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/screens/app_shell.dart';
import 'package:todo/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  try {
    await state.load();
  } catch (_) {
    // Startup must always reach runApp even if state loading fails.
  }
  runApp(
    ChangeNotifierProvider<AppState>.value(value: state, child: const ToDoApp()),
  );
}

/// Root widget: monochrome themes, bilingual localizations and the app shell.
class ToDoApp extends StatelessWidget {
  const ToDoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return MaterialApp(
      title: 'To Do',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(Brightness.light),
      darkTheme: AppTheme.build(Brightness.dark),
      themeMode: state.themeMode,
      locale: state.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: const AppShell(),
    );
  }
}
