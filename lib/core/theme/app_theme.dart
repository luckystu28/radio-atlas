import 'package:material_ui/material_ui.dart';

import 'atlas_palette.dart';

export 'atlas_palette.dart';

/// Radio Atlas design tokens: deep navy / indigo base with teal, cyan and
/// violet gradient accents.
class AppTheme {

  /// The palette in use. Swapped by [apply] when the user picks a theme.
  static AtlasPalette palette = AtlasThemeSpec.sunset.dark!;

  /// Bumped whenever [palette] changes so listeners can rebuild.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static void apply(AtlasPalette next) {
    if (identical(next, palette)) return;
    palette = next;
    revision.value++;
  }

  static Color get background => palette.background;
  static Color get surface => palette.surface;
  static Color get card => palette.card;
  static Color get cardHigh => palette.cardHigh;
  static Color get outline => palette.outline;

  /// Hairline borders and dividers.
  static Color get hairline => palette.hairline;
  static Color get cardTop => palette.cardTop;
  static Color get cardBottom => palette.cardBottom;
  static Color get tileTop => palette.tileTop;
  static Color get tileBottom => palette.tileBottom;
  static Color get track => palette.track;
  static Color get onAccent => palette.onAccent;
  static Color get glass => palette.glass;

  /// Accent roles. Named after the original 1.2.0 colours; each theme maps
  /// its own accents onto them.
  static Color get teal => palette.primary;
  static Color get cyan => palette.secondary;
  static Color get violet => palette.tertiary;
  static Color get blue => palette.blue;

  /// Kept for existing call sites: the primary accent.
  static Color get accent => palette.primary;
  static Color get amber => palette.amber;
  static Color get danger => palette.danger;

  static Color get textPrimary => palette.textPrimary;
  static Color get textSecondary => palette.textSecondary;
  static Color get textMuted => palette.textMuted;

  static const fontFamily = 'Inter';
  static const monoFamily = 'JetBrainsMono';

  static LinearGradient get accentGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [teal, cyan, violet],
      );

  static LinearGradient get accentGradientSoft => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          teal.withValues(alpha: 0.2),
          cyan.withValues(alpha: 0.2),
          violet.withValues(alpha: 0.2),
        ],
      );

  static LinearGradient get heroGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [cardHigh, surface, background],
      );

  /// Shared horizontal inset for page content on Explore and Map.
  static const double pageInset = 16.0;

  /// Shared vertical gap between the Explore/Map headers, controls and content.
  static const double sectionGap = 12.0;

  /// Inner padding of the Filters bar.
  static const double filterBarPaddingH = 12.0;
  static const double filterBarPaddingV = 10.0;

  static const radiusSm = 10.0;
  static const radiusMd = 16.0;
  static const radiusLg = 22.0;

  static TextStyle mono({
    double size = 14,
    FontWeight weight = FontWeight.w600,
    Color? color,
    double? letterSpacing,
  }) =>
      TextStyle(
        fontFamily: monoFamily,
        fontSize: size,
        fontWeight: weight,
        color: color ?? textPrimary,
        letterSpacing: letterSpacing,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static ThemeData dark() => build(palette);

  static ThemeData build(AtlasPalette p) {
    final scheme = ColorScheme.fromSeed(
      seedColor: p.secondary,
      brightness: p.brightness,
      surface: p.surface,
    ).copyWith(
      primary: p.primary,
      onPrimary: p.onAccent,
      secondary: p.secondary,
      tertiary: p.tertiary,
      surface: p.surface,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerHighest: p.cardHigh,
      outline: p.outline,
      outlineVariant: p.outline,
      error: p.danger,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: p.brightness,
      colorScheme: scheme,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: p.background,
    );

    final text = base.textTheme.apply(
      fontFamily: fontFamily,
      bodyColor: p.textPrimary,
      displayColor: p.textPrimary,
    );

    final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusMd));

    return base.copyWith(
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
        headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.1),
      ),
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: p.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: BorderSide(color: p.hairline),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.primary.withValues(alpha: 0.18),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.card,
        hintStyle: TextStyle(color: p.textMuted),
        labelStyle: TextStyle(color: p.textSecondary),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.secondary, width: 1.4),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.card,
        selectedColor: p.primary.withValues(alpha: 0.18),
        side: BorderSide(color: p.hairline),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: p.textPrimary,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: p.primary,
        ),
        checkmarkColor: p.primary,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: p.onAccent,
          shape: rounded,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.hairline),
          shape: rounded,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.primary,
          textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600),
        ),
      ),
      dividerTheme: DividerThemeData(color: p.hairline, thickness: 1, space: 1),
      listTileTheme: ListTileThemeData(
        iconColor: p.textSecondary,
        textColor: p.textPrimary,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: p.textSecondary,
        collapsedIconColor: p.textSecondary,
        textColor: p.textPrimary,
        collapsedTextColor: p.textPrimary,
        shape: Border(),
        collapsedShape: Border(),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: p.surface,
        showDragHandle: false,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusLg)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.cardHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusMd)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.cardHigh,
        contentTextStyle: TextStyle(fontFamily: fontFamily, color: p.textPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.primary,
        linearTrackColor: p.track,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.onAccent : p.textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.primary : p.cardHigh,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.primary : p.outline,
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _FadeSlideTransitionsBuilder(),
          TargetPlatform.iOS: _FadeSlideTransitionsBuilder(),
          TargetPlatform.linux: _FadeSlideTransitionsBuilder(),
          TargetPlatform.macOS: _FadeSlideTransitionsBuilder(),
          TargetPlatform.windows: _FadeSlideTransitionsBuilder(),
        },
      ),
    );
  }
}

/// Soft fade with a short upward slide for pushed pages.
class _FadeSlideTransitionsBuilder extends PageTransitionsBuilder {
  const _FadeSlideTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.035), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }
}

Color serviceColor(String serviceType) {
  final color = _serviceColor(serviceType);
  // The category colours are tuned for dark surfaces; darken them on light
  // themes so chip text keeps WCAG AA contrast.
  if (AppTheme.palette.isDark && serviceType == 'Marine') {
    // A lighter blue keeps Marine chip text above WCAG AA on dark tiles.
    return const Color(0xFF7AAAFF);
  }
  if (!AppTheme.palette.isDark) {
    final hsl = HSLColor.fromColor(color);
    return hsl.withLightness((hsl.lightness * 0.42).clamp(0.0, 0.34)).withSaturation(
      (hsl.saturation * 0.9).clamp(0.0, 1.0),
    ).toColor();
  }
  return color;
}

Color _serviceColor(String serviceType) {
  switch (serviceType) {
    case 'Public Safety':
      return const Color(0xFFFF7A7A);
    case 'Amateur/Ham':
      return const Color(0xFF3FE0D0);
    case 'Broadcast FM/AM':
      return const Color(0xFF8AA4FF);
    case 'GMRS/FRS':
      return const Color(0xFFF5C542);
    case 'Aviation':
      return const Color(0xFF5AD1FF);
    case 'Marine':
      return const Color(0xFF4D8DFF);
    case 'NOAA Weather':
      return const Color(0xFFB79CFF);
    case 'Business/Industrial':
      return const Color(0xFFFFA85C);
    case 'CB/MURS':
      return const Color(0xFFE58CFF);
    default:
      return const Color(0xFF90A4AE);
  }
}
