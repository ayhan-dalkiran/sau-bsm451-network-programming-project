import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'l10n/app_localizations.dart';
import 'state/providers.dart';
import 'state/settings.dart';
import 'ui/screens/app_shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs)],
      child: const SecureChatApp(),
    ),
  );
}

class SecureChatApp extends ConsumerWidget {
  const SecureChatApp({super.key});

  static final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    // Remembered credentials are tried once at start-up; the splash screen covers that short wait.
    final restoring = ref.watch(restoreProvider).isLoading;

    // When the session on screen ends (logout, or signed in on another device), close any open chat or
    // dialog so the sign-in form shows.
    ref.listen(sessionProvider, (previous, next) {
      if (previous != null && next == null) _navigator.currentState?.popUntil((r) => r.isFirst);
    });

    return MaterialApp(
      navigatorKey: _navigator,
      onGenerateTitle: (context) => AppLocalizations.of(context).appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: settings.themeMode,
      locale: settings.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: restoring ? const Scaffold(body: Center(child: CircularProgressIndicator())) : const AppShell(),
    );
  }
}
