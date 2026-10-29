import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// No CA certificate: none pasted in the settings and none bundled as assets/ca.crt.
class CaMissingException implements Exception {
  const CaMissingException();
}

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.localeCode,
    // 10.0.2.2 is how the Android emulator reaches the host machine.
    this.host = '10.0.2.2',
    this.port = 9000,
    this.caPem = '',
  });

  final ThemeMode themeMode;

  /// "tr", "en", or null to follow the system language.
  final String? localeCode;
  final String host;
  final int port;

  /// Pasted CA certificate. Empty means use the bundled asset.
  final String caPem;

  Locale? get locale => localeCode == null ? null : Locale(localeCode!);

  AppSettings copyWith({ThemeMode? themeMode, String? host, int? port, String? caPem}) => AppSettings(
        themeMode: themeMode ?? this.themeMode,
        localeCode: localeCode,
        host: host ?? this.host,
        port: port ?? this.port,
        caPem: caPem ?? this.caPem,
      );

  /// The CA that signs the server and every user certificate, our only trust anchor.
  Future<String> loadCaPem() async {
    if (caPem.trim().isNotEmpty) return caPem;
    try {
      return await rootBundle.loadString('assets/ca.crt');
    } catch (_) {
      throw const CaMissingException();
    }
  }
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
      host: prefs.getString('host') ?? defaults.host,
      port: prefs.getInt('port') ?? defaults.port,
      caPem: prefs.getString('ca_pem') ?? defaults.caPem,
    );
  }

  SharedPreferences get _prefs => ref.read(prefsProvider);

  void setThemeMode(ThemeMode mode) {
    _prefs.setString('theme_mode', mode.name);
    state = state.copyWith(themeMode: mode);
  }

  void setLocale(String? code) {
    code == null ? _prefs.remove('locale') : _prefs.setString('locale', code);
    state = AppSettings(
      themeMode: state.themeMode,
      localeCode: code,
      host: state.host,
      port: state.port,
      caPem: state.caPem,
    );
  }

  void setServer({required String host, required int port, required String caPem}) {
    _prefs
      ..setString('host', host)
      ..setInt('port', port)
      ..setString('ca_pem', caPem);
    state = state.copyWith(host: host, port: port, caPem: caPem);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
