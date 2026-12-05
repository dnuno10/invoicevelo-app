import 'package:flutter/material.dart';

class AppColorPalette {
  const AppColorPalette({
    required this.primary,
    required this.accent,
    required this.white,
    required this.background,
    required this.container,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.success,
    required this.error,
    required this.warning,
    required this.muted,
    required this.mutedStrong,
    required this.ink,
    required this.onInk,
    required this.rail,
    required this.successSoft,
    required this.errorSoft,
    required this.hover,
  });

  final Color primary;
  final Color accent;
  final Color white;
  final Color background;
  final Color container;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color success;
  final Color error;
  final Color warning;

  /// Soft gray fill: pills, chips, inner panels, inputs, selected nav items.
  final Color muted;

  /// Slightly darker gray for hover / pressed states on [muted] surfaces.
  final Color mutedStrong;

  /// Near-black for strong buttons (play / send), toasts and tooltips.
  final Color ink;

  /// Foreground on top of [ink].
  final Color onInk;

  /// Background of the narrow navigation rail.
  final Color rail;

  /// Mint tint used for positive panels (e.g. "Recording" strip).
  final Color successSoft;

  /// Rose tint used for destructive panels.
  final Color errorSoft;

  /// Very soft hover fill for navigable elements.
  final Color hover;
}

/// White surfaces, near-black ink, soft gray pills and solid colour tiles.
class AppColors {
  /// Solid tile colours (bento cards, event/feature tiles, step badges).
  static const tileBlue = Color(0xFF3358EA);
  static const tileGreen = Color(0xFF7BC47F);
  static const tileOrange = Color(0xFFD48D45);
  static const tileDark = Color(0xFF474643);
  static const tileLime = Color(0xFF8ACB56);
  static const tilePurple = Color(0xFF5A4FE3);

  /// Square dot inside section pills ("■ Create album").
  static const sectionDot = Color(0xFF4F46E5);

  /// Square dot on the active sidebar item.
  static const navDot = Color(0xFF7BC47F);

  /// Tile colours in display order.
  static const tiles = [
    tileBlue,
    tileGreen,
    tileOrange,
    tileDark,
    tileLime,
    tilePurple,
  ];

  static const AppColorPalette lightPalette = AppColorPalette(
    primary: Color(0xFF3358EA),
    accent: Color(0xFFE0485F),
    white: Color(0xFFFFFFFF),
    background: Color(0xFFFFFFFF),
    container: Color(0xFFFFFFFF),
    border: Color(0xFFE6E6E6),
    textPrimary: Color(0xFF111111),
    textSecondary: Color(0xFF5C5C5C),
    textMuted: Color(0xFF9A9A9A),
    success: Color(0xFF2F9E5B),
    error: Color(0xFFE0485F),
    warning: Color(0xFFD48D45),
    muted: Color(0xFFF0F0F0),
    mutedStrong: Color(0xFFE4E4E4),
    ink: Color(0xFF111111),
    onInk: Color(0xFFFFFFFF),
    rail: Color(0xFFFFFFFF),
    successSoft: Color(0xFFEAF6EC),
    errorSoft: Color(0xFFFCEBEE),
    hover: Color(0xFFF6F6F6),
  );

  static const AppColorPalette darkPalette = AppColorPalette(
    primary: Color(0xFF5C8DFF),
    accent: Color(0xFFF07A8E),
    white: Color(0xFF1C1C1F),
    background: Color(0xFF141416),
    container: Color(0xFF1C1C1F),
    border: Color(0xFF2E2E33),
    textPrimary: Color(0xFFF5F5F7),
    textSecondary: Color(0xFFA1A1A8),
    textMuted: Color(0xFF6E6E76),
    success: Color(0xFF5CC18A),
    error: Color(0xFFF07A8E),
    warning: Color(0xFFF5B640),
    muted: Color(0xFF26262A),
    mutedStrong: Color(0xFF313136),
    ink: Color(0xFFF5F5F7),
    onInk: Color(0xFF111113),
    rail: Color(0xFF18181B),
    successSoft: Color(0xFF1C2C23),
    errorSoft: Color(0xFF2E1D22),
    hover: Color(0xFF212124),
  );

  static AppColorPalette _currentPalette = lightPalette;

  static void syncThemeMode(ThemeMode mode) {
    _currentPalette = mode == ThemeMode.dark ? darkPalette : lightPalette;
  }

  static bool get isDark => identical(_currentPalette, darkPalette);

  static Color get primary => _currentPalette.primary;
  static Color get accent => _currentPalette.accent;
  static Color get white => _currentPalette.white;
  static Color get background => _currentPalette.background;
  static Color get container => _currentPalette.container;
  static Color get border => _currentPalette.border;
  static Color get textPrimary => _currentPalette.textPrimary;
  static Color get textSecondary => _currentPalette.textSecondary;
  static Color get textMuted => _currentPalette.textMuted;
  static Color get success => _currentPalette.success;
  static Color get error => _currentPalette.error;
  static Color get warning => _currentPalette.warning;
  static Color get muted => _currentPalette.muted;
  static Color get mutedStrong => _currentPalette.mutedStrong;
  static Color get ink => _currentPalette.ink;
  static Color get onInk => _currentPalette.onInk;
  static Color get rail => _currentPalette.rail;
  static Color get successSoft => _currentPalette.successSoft;
  static Color get errorSoft => _currentPalette.errorSoft;
  static Color get hover => _currentPalette.hover;

  /// Shadows are intentionally disabled (flat Muse look). Kept as empty
  /// lists so existing `boxShadow:` call sites keep compiling.
  static const List<BoxShadow> softShadow = [];
  static const List<BoxShadow> floatingShadow = [];
}
