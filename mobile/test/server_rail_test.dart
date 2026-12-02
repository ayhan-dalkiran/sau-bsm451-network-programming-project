import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:securechat_mobile/l10n/app_localizations.dart';
import 'package:securechat_mobile/state/settings.dart';
import 'package:securechat_mobile/ui/screens/app_shell.dart';
import 'package:securechat_mobile/ui/widgets/server_rail.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the server rail is hidden until the menu button is tapped, and hides again', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AppShell(),
      ),
    ));
    await tester.pumpAndSettle();

    double railWidth() => tester.getSize(find.ancestor(of: find.byType(ServerRail), matching: find.byType(AnimatedAlign))).width;

    expect(railWidth(), 0);

    await tester.tap(find.byType(RailToggleButton));
    await tester.pumpAndSettle();
    expect(railWidth(), ServerRail.width);
    expect(find.byIcon(Icons.menu_open), findsOneWidget);

    await tester.tap(find.byType(RailToggleButton));
    await tester.pumpAndSettle();
    expect(railWidth(), 0);
  });
}
