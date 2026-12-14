import 'package:flutter/material.dart';

/// Semantic colors the Material [ColorScheme] doesn't carry (positive gains,
/// soft warnings). Negative maps to [ColorScheme.error], accent to primary.
@immutable
class CalmColors extends ThemeExtension<CalmColors> {
  final Color positive;
  final Color warning;

  const CalmColors({required this.positive, required this.warning});

  static const _fallback = CalmColors(
    positive: Color(0xFF46C98B),
    warning: Color(0xFFF0A13B),
  );

  /// Convenience lookup with a safe fallback.
  static CalmColors of(BuildContext context) {
    return Theme.of(context).extension<CalmColors>() ?? _fallback;
  }

  @override
  CalmColors copyWith({Color? positive, Color? warning}) {
    return CalmColors(
      positive: positive ?? this.positive,
      warning: warning ?? this.warning,
    );
  }

  @override
  CalmColors lerp(ThemeExtension<CalmColors>? other, double t) {
    if (other is! CalmColors) return this;
    return CalmColors(
      positive: Color.lerp(positive, other.positive, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
    );
  }
}

class AppTheme {
  // Charcoal and off-white, with violet kept for things you can press. The
  // accent is light, so fills carry DARK text: white on it fails 3.2:1.
  static const accent = Color(0xFF9083F0);

  /// The accent as text: lighter, to stay readable at small sizes.
  static const accentText = Color(0xFFB0A6F7);
  static const ground = Color(0xFF101113);
  static const surface = Color(0xFF1C1D21);
  static const surface2 = Color(0xFF2A2B30);
  static const text = Color(0xFFECECEE);
  static const muted = Color(0xFFA3A5AC);
  static const positive = Color(0xFF5CC995);
  static const negative = Color(0xFFF47C80);
  static const warning = Color(0xFFF0A13B);
  static const _hairline = Color(0x14FFFFFF); // white 8%
  static const _hairlineStrong = Color(0x2EFFFFFF); // white 18%

  /// The one loud thing on a screen: the block holding its main number. Change
  /// these three together to recolour every one of them.
  static const block = Color(0xFFECECEE);
  static const onBlock = Color(0xFF101113);
  static const onBlockMuted = Color(0xFF4B4D54);

  static const font = 'Anek Latin';

  /// Only for the name of the app, written in Hindi. The bundled file holds
  /// those letters and nothing else.
  static const titleFont = 'Rozha One';

  /// Corners come in three sizes: blocks, controls, and pills (999).
  static const double blockRadius = 24;
  static const double controlRadius = 14;

  /// Text inside every block starts here, so it lines up from one block to the
  /// next. A block that starts with an icon uses [iconInset] instead.
  static const double blockInset = 20;
  static const double iconInset = 16;
  static const EdgeInsets blockPadding = EdgeInsets.symmetric(
    horizontal: blockInset,
    vertical: 16,
  );

  /// Between two columns on a wide screen. Columns are always equally wide.
  static const double columnGap = 24;

  /// The app has one theme. Screens read colours from here or the scheme, so a
  /// light one can be added without touching them.
  static ThemeData get darkTheme {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
        ).copyWith(
          primary: accent,
          onPrimary: ground,
          secondary: accent,
          onSecondary: ground,
          secondaryContainer: surface2,
          onSecondaryContainer: text,
          surface: surface,
          onSurface: text,
          onSurfaceVariant: muted,
          surfaceContainerHighest: surface2,
          tertiary: positive,
          error: negative,
          onError: Colors.white,
          outline: _hairlineStrong,
          outlineVariant: _hairline,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      // Transparent so the global AmbientBackground provides the ground.
      scaffoldBackgroundColor: Colors.transparent,
      colorScheme: scheme,
      fontFamily: font,
      textTheme: _textTheme(),
      dividerColor: _hairline,
      // Desktop pointer states per spec: hover white 4%, pressed white 6%.
      hoverColor: const Color(0x0AFFFFFF),
      highlightColor: const Color(0x0FFFFFFF),
      // Thin unobtrusive scrollbars on web/desktop.
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(8),
        radius: const Radius.circular(4),
        crossAxisMargin: 2,
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered)
              ? const Color(0x47FFFFFF)
              : const Color(0x2EFFFFFF),
        ),
      ),
      extensions: const [CalmColors(positive: positive, warning: warning)],
      appBarTheme: const AppBarTheme(
        elevation: 0,
        centerTitle: false,
        backgroundColor: Colors.transparent,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontFamily: font,
          fontSize: 24,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: text,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(blockRadius),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: ground,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
          // styleFrom's textStyle REPLACES labelLarge rather than merging, so
          // the family has to be repeated — without it filled buttons fall
          // back to the platform font while the rest of the app is Inter.
          disabledBackgroundColor: surface2,
          disabledForegroundColor: muted,
          minimumSize: const Size(64, 46),
          textStyle: const TextStyle(
            fontFamily: font,
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: surface2,
          foregroundColor: text,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: accentText,
          // The same height as a filled one: the two often sit together.
          minimumSize: const Size(64, 46),
          side: const BorderSide(color: Color(0x809083F0)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accentText,
          minimumSize: const Size(48, 44),
          textStyle: const TextStyle(
            fontFamily: font,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: ground,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: StadiumBorder(),
        extendedTextStyle: TextStyle(
          fontFamily: font,
          fontSize: 16.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      iconButtonTheme: const IconButtonThemeData(
        style: ButtonStyle(foregroundColor: WidgetStatePropertyAll(text)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(blockRadius),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? ground : muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? accent : surface2,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.transparent
              : _hairlineStrong,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        side: BorderSide.none,
        iconTheme: const IconThemeData(size: 18, color: muted),
        labelStyle: const TextStyle(
          fontFamily: font,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: text,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface2,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: const BorderSide(color: accent, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// One family, Anek Latin. Big numbers and titles are heavy and tight, the
  /// rest is plain. It runs small for its size, so everything is a step up from
  /// Material's defaults. Tabular figures, so amounts line up in columns.
  static TextTheme _textTheme() {
    TextStyle style(double size, FontWeight weight, {double spacing = 0}) =>
        TextStyle(
          fontFamily: font,
          fontSize: size,
          fontWeight: weight,
          letterSpacing: spacing,
          height: 1.3,
          color: text,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    const heavy = FontWeight.w800;
    const bold = FontWeight.w700;
    const semi = FontWeight.w600;
    const plain = FontWeight.w400;

    return TextTheme(
      displayLarge: style(64, heavy, spacing: -2),
      displayMedium: style(54, heavy, spacing: -1.6),
      displaySmall: style(44, heavy, spacing: -1.2),
      headlineLarge: style(36, heavy, spacing: -1),
      headlineMedium: style(30, heavy, spacing: -0.7),
      headlineSmall: style(26, heavy, spacing: -0.5),
      titleLarge: style(22, bold, spacing: -0.2),
      titleMedium: style(17.5, semi),
      titleSmall: style(16, semi),
      bodyLarge: style(17, plain),
      bodyMedium: style(16, plain),
      bodySmall: style(14.5, plain),
      labelLarge: style(16, semi),
      labelMedium: style(14.5, semi),
      labelSmall: style(13.5, FontWeight.w500),
    );
  }
}
