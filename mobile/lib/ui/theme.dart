import 'package:material_ui/material_ui.dart';

/// Colours that Material's ColorScheme has no slot for: chat bubbles, wallpaper and ticks.
@immutable
class ChatColors extends ThemeExtension<ChatColors> {
  const ChatColors({
    required this.outgoing,
    required this.incoming,
    required this.wallpaper,
    required this.subtle,
    required this.tick,
  });

  final Color outgoing;
  final Color incoming;
  final Color wallpaper;
  final Color subtle;
  final Color tick;

  static const light = ChatColors(
    outgoing: Color(0xFFD9FDD3),
    incoming: Colors.white,
    wallpaper: Color(0xFFECE5DD),
    subtle: Color(0xFF667781),
    tick: Color(0xFF53BDEB),
  );

  static const dark = ChatColors(
    outgoing: Color(0xFF005C4B),
    incoming: Color(0xFF1F2C34),
    wallpaper: Color(0xFF0B141A),
    subtle: Color(0xFF8696A0),
    tick: Color(0xFF53BDEB),
  );

  @override
  ChatColors copyWith({Color? outgoing, Color? incoming, Color? wallpaper, Color? subtle, Color? tick}) => ChatColors(
        outgoing: outgoing ?? this.outgoing,
        incoming: incoming ?? this.incoming,
        wallpaper: wallpaper ?? this.wallpaper,
        subtle: subtle ?? this.subtle,
        tick: tick ?? this.tick,
      );

  @override
  ChatColors lerp(ChatColors? other, double t) => other == null
      ? this
      : ChatColors(
          outgoing: Color.lerp(outgoing, other.outgoing, t)!,
          incoming: Color.lerp(incoming, other.incoming, t)!,
          wallpaper: Color.lerp(wallpaper, other.wallpaper, t)!,
          subtle: Color.lerp(subtle, other.subtle, t)!,
          tick: Color.lerp(tick, other.tick, t)!,
        );
}

extension ChatColorsOf on BuildContext {
  ChatColors get chatColors => Theme.of(this).extension<ChatColors>()!;
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final primary = dark ? const Color(0xFF00A884) : const Color(0xFF008069);
  final bar = dark ? const Color(0xFF1F2C34) : const Color(0xFF008069);
  final surface = dark ? const Color(0xFF111B21) : Colors.white;

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF008069), brightness: brightness).copyWith(
      primary: primary,
      onPrimary: Colors.white,
      surface: surface,
    ),
    scaffoldBackgroundColor: surface,
    appBarTheme: AppBarTheme(
      backgroundColor: bar,
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primary,
      foregroundColor: Colors.white,
    ),
    dividerTheme: DividerThemeData(color: dark ? const Color(0xFF222D34) : const Color(0xFFE9EDEF), space: 1),
    extensions: [dark ? ChatColors.dark : ChatColors.light],
  );
}
