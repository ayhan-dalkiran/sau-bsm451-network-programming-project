import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App-wide preferences. Server addresses are per server, in servers.dart.
class AppSettings {
  const AppSettings({this.themeMode = ThemeMode.system, this.localeCode});

  final ThemeMode themeMode;

  /// "tr", "en", or null to follow the system language.
  final String? localeCode;

  Locale? get locale => localeCode == null ? null : Locale(localeCode!);
}

final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('Override in main()'));

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final prefs = ref.read(prefsProvider);
    const defaults = AppSettings();
    return AppSettings(
      themeMode: ThemeMode.values.asNameMap()[prefs.getString('theme_mode')] ?? defaults.themeMode,
      localeCode: prefs.getString('locale'),
    );
  }

  SharedPreferences get _prefs => ref.read(prefsProvider);

  void setThemeMode(ThemeMode mode) {
    _prefs.setString('theme_mode', mode.name);
    state = AppSettings(themeMode: mode, localeCode: state.localeCode);
  }

  void setLocale(String? code) {
    code == null ? _prefs.remove('locale') : _prefs.setString('locale', code);
    state = AppSettings(themeMode: state.themeMode, localeCode: code);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
