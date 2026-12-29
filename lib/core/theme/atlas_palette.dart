import 'package:material_ui/material_ui.dart';

/// Brightness preference chosen in Settings > Appearance.
enum BrightnessPreference {
  system('Follow system'),
  dark('Always dark'),
  light('Always light');

  const BrightnessPreference(this.label);
  final String label;

  static BrightnessPreference byName(String? name) =>
      values.firstWhere((b) => b.name == name, orElse: () => BrightnessPreference.dark);
}

/// Colours of the fluted-glass wave: a vertical gradient plus the tint of the
/// ridge highlights and the shade of the grooves between ridges.
class GlassWavePalette {
  const GlassWavePalette({
    required this.stops,
    required this.highlight,
    required this.groove,
    this.highlightStrength = 1.0,
    this.grooveStrength = 1.0,
  });

  /// Gradient colours from top to bottom, evenly spaced.
  final List<Color> stops;
  final Color highlight;
  final Color groove;
  final double highlightStrength;
  final double grooveStrength;
}

/// Every colour token the UI uses, for one theme in one brightness.
class AtlasPalette {
  const AtlasPalette({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.card,
    required this.cardHigh,
    required this.cardTop,
    required this.cardBottom,
    required this.tileTop,
    required this.tileBottom,
    required this.outline,
    required this.hairline,
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.blue,
    required this.onAccent,
    required this.amber,
    required this.danger,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.track,
    required this.wave,
    required this.scrim,
    required this.glass,
  });

  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color card;
  final Color cardHigh;

  /// Glow-card fill gradient.
  final Color cardTop;
  final Color cardBottom;

  /// Frequency-tile fill gradient.
  final Color tileTop;
  final Color tileBottom;
  final Color outline;

  /// Translucent hairline / border tint.
  final Color hairline;

  final Color primary;
  final Color secondary;
  final Color tertiary;
  final Color blue;

  /// Text / icon colour drawn on top of the accent gradient.
  final Color onAccent;
  final Color amber;
  final Color danger;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;

  /// Track colour of progress bars.
  final Color track;

  final GlassWavePalette wave;

  /// Scrim laid over the waves so header text stays legible.
  final Color scrim;

  /// Tint of frosted-glass panels.
  final Color glass;

  bool get isDark => brightness == Brightness.dark;
}

/// A selectable app theme. Some themes ship a dark and a light variant.
class AtlasThemeSpec {
  const AtlasThemeSpec({
    required this.id,
    required this.name,
    required this.description,
    this.dark,
    this.light,
  }) : assert(dark != null || light != null);

  final String id;
  final String name;
  final String description;
  final AtlasPalette? dark;
  final AtlasPalette? light;

  bool get hasBoth => dark != null && light != null;

  /// Picks the variant for [brightness], falling back to the only one there is.
  AtlasPalette resolve(Brightness brightness) {
    if (brightness == Brightness.light) return light ?? dark!;
    return dark ?? light!;
  }

  /// The variant shown in the picker when nothing constrains brightness.
  AtlasPalette get preview => dark ?? light!;

  static AtlasThemeSpec byId(String? id) =>
      all.firstWhere((t) => t.id == id, orElse: () => all.first);

  static const all = <AtlasThemeSpec>[sunset, aqua, midnight, ember, amoled, daylight];

  // ---------------------------------------------------------------- Sunset
  static const sunset = AtlasThemeSpec(
    id: 'sunset',
    name: 'Sunset Glass',
    description: 'Indigo, fuchsia, coral and peach fluted glass',
    dark: AtlasPalette(
      brightness: Brightness.dark,
      background: Color(0xFF120A2E),
      surface: Color(0xFF1A0F3D),
      card: Color(0xFF221449),
      cardHigh: Color(0xFF2C1B58),
      cardTop: Color(0xFF291852),
      cardBottom: Color(0xFF1D1040),
      tileTop: Color(0xFF26164F),
      tileBottom: Color(0xFF1E1142),
      outline: Color(0xFF3D2A6B),
      hairline: Color(0x33C9A6FF),
      primary: Color(0xFFFF9A7A),
      secondary: Color(0xFFF07BC4),
      tertiary: Color(0xFFC3A6FF),
      blue: Color(0xFFA99BFF),
      onAccent: Color(0xFF230A2E),
      amber: Color(0xFFF8CB6A),
      danger: Color(0xFFFF7B8A),
      textPrimary: Color(0xFFFBF4FF),
      textSecondary: Color(0xFFCDBFE6),
      textMuted: Color(0xFFA293C4),
      track: Color(0xFF2E1E5C),
      scrim: Color(0xFF0E0726),
      glass: Color(0xFF1C0F40),
      wave: GlassWavePalette(
        stops: [
          Color(0xFF22104F),
          Color(0xFF241058),
          Color(0xFF3A1862),
          Color(0xFF5E2272),
          Color(0xFF842C7D),
          Color(0xFFA63877),
          Color(0xFFC9407E),
          Color(0xFFE44F75),
          Color(0xFFF0566A),
          Color(0xFFF3605F),
          Color(0xFFF36E59),
          Color(0xFFEE744E),
          Color(0xFFE28652),
          Color(0xFFDC9071),
          Color(0xFFD9BE92),
          Color(0xFFD2C095),
        ],
        highlight: Color(0xFFFFF6EE),
        groove: Color(0xFF1A0838),
      ),
    ),
    light: AtlasPalette(
      brightness: Brightness.light,
      background: Color(0xFFFDF5F3),
      surface: Color(0xFFFFFAF8),
      card: Color(0xFFFFFFFF),
      cardHigh: Color(0xFFF8E9EA),
      cardTop: Color(0xFFFFFFFF),
      cardBottom: Color(0xFFFCEFF0),
      tileTop: Color(0xFFFFFFFF),
      tileBottom: Color(0xFFFDF1F1),
      outline: Color(0xFFE6CDD3),
      hairline: Color(0x33A0407A),
      primary: Color(0xFFA8225A),
      secondary: Color(0xFF8A2A8E),
      tertiary: Color(0xFF5B3AA8),
      blue: Color(0xFF4E45A8),
      onAccent: Color(0xFFFFFFFF),
      amber: Color(0xFF7A5200),
      danger: Color(0xFFB3261E),
      textPrimary: Color(0xFF2A1233),
      textSecondary: Color(0xFF5E4668),
      textMuted: Color(0xFF6E5878),
      track: Color(0xFFF0DCE0),
      scrim: Color(0xFFFFF8F6),
      glass: Color(0xFFFFF8F6),
      wave: GlassWavePalette(
        stops: [
          Color(0xFFD9CCF5),
          Color(0xFFE2C8F3),
          Color(0xFFF0C2EA),
          Color(0xFFF9BDDD),
          Color(0xFFFDC0CC),
          Color(0xFFFECBBD),
          Color(0xFFFDD9BE),
          Color(0xFFFBE7CC),
        ],
        highlight: Color(0xFFFFFFFF),
        groove: Color(0xFF8A5A9A),
        highlightStrength: 0.9,
        grooveStrength: 0.55,
      ),
    ),
  );

  // ------------------------------------------------------------------ Aqua
  static const aqua = AtlasThemeSpec(
    id: 'aqua',
    name: 'Aqua Glass',
    description: 'Teal and cyan glass on deep navy',
    dark: AtlasPalette(
      brightness: Brightness.dark,
      background: Color(0xFF070C1E),
      surface: Color(0xFF0D1430),
      card: Color(0xFF131C3B),
      cardHigh: Color(0xFF1A2549),
      cardTop: Color(0xFF17234A),
      cardBottom: Color(0xFF101838),
      tileTop: Color(0xFF152043),
      tileBottom: Color(0xFF111A36),
      outline: Color(0xFF26335C),
      hairline: Color(0x338FB4FF),
      primary: Color(0xFF3FE0D0),
      secondary: Color(0xFF35C6F4),
      tertiary: Color(0xFFA78BFA),
      blue: Color(0xFF5C8DFF),
      onAccent: Color(0xFF03141A),
      amber: Color(0xFFF5C542),
      danger: Color(0xFFFF6B6B),
      textPrimary: Color(0xFFF2F5FF),
      textSecondary: Color(0xFFA3AFD1),
      textMuted: Color(0xFF8593BA),
      track: Color(0xFF1C2850),
      scrim: Color(0xFF050A1A),
      glass: Color(0xFF0D1430),
      wave: GlassWavePalette(
        stops: [
          Color(0xFF06122E),
          Color(0xFF07203F),
          Color(0xFF06304F),
          Color(0xFF05435E),
          Color(0xFF075A6C),
          Color(0xFF0B727A),
          Color(0xFF128C8A),
          Color(0xFF22A79A),
          Color(0xFF3FC0AC),
          Color(0xFF6FD6C0),
          Color(0xFFA6E8D6),
          Color(0xFFCFF5EA),
        ],
        highlight: Color(0xFFEFFFFB),
        groove: Color(0xFF020A1C),
      ),
    ),
    light: AtlasPalette(
      brightness: Brightness.light,
      background: Color(0xFFF2F8F8),
      surface: Color(0xFFF9FCFC),
      card: Color(0xFFFFFFFF),
      cardHigh: Color(0xFFE3F0F0),
      cardTop: Color(0xFFFFFFFF),
      cardBottom: Color(0xFFEDF6F6),
      tileTop: Color(0xFFFFFFFF),
      tileBottom: Color(0xFFF0F8F8),
      outline: Color(0xFFC9DEDE),
      hairline: Color(0x330B6E6A),
      primary: Color(0xFF0A6B64),
      secondary: Color(0xFF0A5F8A),
      tertiary: Color(0xFF5A45A8),
      blue: Color(0xFF2B55B0),
      onAccent: Color(0xFFFFFFFF),
      amber: Color(0xFF755000),
      danger: Color(0xFFB3261E),
      textPrimary: Color(0xFF0B1F24),
      textSecondary: Color(0xFF3F565C),
      textMuted: Color(0xFF526A70),
      track: Color(0xFFD8E8E8),
      scrim: Color(0xFFF6FBFB),
      glass: Color(0xFFF6FBFB),
      wave: GlassWavePalette(
        stops: [
          Color(0xFFC9DDF5),
          Color(0xFFBFE3F2),
          Color(0xFFB8EAEB),
          Color(0xFFBDEFE0),
          Color(0xFFCFF4E4),
          Color(0xFFE2F8EE),
        ],
        highlight: Color(0xFFFFFFFF),
        groove: Color(0xFF3C7F8C),
        highlightStrength: 0.9,
        grooveStrength: 0.5,
      ),
    ),
  );

  // -------------------------------------------------------------- Midnight
  static const midnight = AtlasThemeSpec(
    id: 'midnight',
    name: 'Midnight Violet',
    description: 'Violet and blue glass on near-black',
    dark: AtlasPalette(
      brightness: Brightness.dark,
      background: Color(0xFF07060F),
      surface: Color(0xFF0E0C1C),
      card: Color(0xFF151228),
      cardHigh: Color(0xFF1D1936),
      cardTop: Color(0xFF1A1633),
      cardBottom: Color(0xFF110E24),
      tileTop: Color(0xFF18142F),
      tileBottom: Color(0xFF120F25),
      outline: Color(0xFF2E2850),
      hairline: Color(0x33A99BFF),
      primary: Color(0xFFB9A3FF),
      secondary: Color(0xFF8C9BFF),
      tertiary: Color(0xFFE0A6FF),
      blue: Color(0xFF7F8CFF),
      onAccent: Color(0xFF0E0824),
      amber: Color(0xFFF5C542),
      danger: Color(0xFFFF7A8A),
      textPrimary: Color(0xFFF3F0FF),
      textSecondary: Color(0xFFB4AED6),
      textMuted: Color(0xFF8E88B4),
      track: Color(0xFF221D40),
      scrim: Color(0xFF05040C),
      glass: Color(0xFF0E0C1C),
      wave: GlassWavePalette(
        stops: [
          Color(0xFF05040C),
          Color(0xFF0B0820),
          Color(0xFF140E38),
          Color(0xFF1F1654),
          Color(0xFF2C1F72),
          Color(0xFF3A2A8E),
          Color(0xFF4536A6),
          Color(0xFF4C48BC),
          Color(0xFF565ECC),
          Color(0xFF6A74DC),
          Color(0xFF8A8EEA),
        ],
        highlight: Color(0xFFF1EEFF),
        groove: Color(0xFF02020A),
      ),
    ),
  );

  // ----------------------------------------------------------------- Ember
  static const ember = AtlasThemeSpec(
    id: 'ember',
    name: 'Ember',
    description: 'Warm amber, orange and red glass, easy on night vision',
    dark: AtlasPalette(
      brightness: Brightness.dark,
      background: Color(0xFF120A07),
      surface: Color(0xFF1C100B),
      card: Color(0xFF261610),
      cardHigh: Color(0xFF321E15),
      cardTop: Color(0xFF2C1A12),
      cardBottom: Color(0xFF20120C),
      tileTop: Color(0xFF2A1911),
      tileBottom: Color(0xFF21130D),
      outline: Color(0xFF4A2E20),
      hairline: Color(0x33FFB27A),
      primary: Color(0xFFFFB15A),
      secondary: Color(0xFFFF8A4C),
      tertiary: Color(0xFFFF6F61),
      blue: Color(0xFFFFA06A),
      onAccent: Color(0xFF26100A),
      amber: Color(0xFFFFD27A),
      danger: Color(0xFFFF7B6B),
      textPrimary: Color(0xFFFFF4EC),
      textSecondary: Color(0xFFD8B9A8),
      textMuted: Color(0xFFB3927F),
      track: Color(0xFF3A241A),
      scrim: Color(0xFF0E0705),
      glass: Color(0xFF1C100B),
      wave: GlassWavePalette(
        stops: [
          Color(0xFF1A0806),
          Color(0xFF2E0C08),
          Color(0xFF4A120B),
          Color(0xFF6A1B0E),
          Color(0xFF8C2710),
          Color(0xFFAD3712),
          Color(0xFFCC4C16),
          Color(0xFFE4651E),
          Color(0xFFF2802A),
          Color(0xFFF89E42),
          Color(0xFFFCBE66),
          Color(0xFFFFD992),
        ],
        highlight: Color(0xFFFFF1D6),
        groove: Color(0xFF140402),
      ),
    ),
  );

  // ---------------------------------------------------------------- AMOLED
  static const amoled = AtlasThemeSpec(
    id: 'amoled',
    name: 'AMOLED Black',
    description: 'Pure black surfaces to save battery, subtle glass accents',
    dark: AtlasPalette(
      brightness: Brightness.dark,
      background: Color(0xFF000000),
      surface: Color(0xFF000000),
      card: Color(0xFF0A0A0C),
      cardHigh: Color(0xFF141418),
      cardTop: Color(0xFF101014),
      cardBottom: Color(0xFF060608),
      tileTop: Color(0xFF0E0E12),
      tileBottom: Color(0xFF070709),
      outline: Color(0xFF26262E),
      hairline: Color(0x33FFFFFF),
      primary: Color(0xFF7DE3FF),
      secondary: Color(0xFFB39DFF),
      tertiary: Color(0xFFFF9AD5),
      blue: Color(0xFF8FB4FF),
      onAccent: Color(0xFF000000),
      amber: Color(0xFFF5C542),
      danger: Color(0xFFFF7A7A),
      textPrimary: Color(0xFFF4F4F6),
      textSecondary: Color(0xFFB4B4BE),
      textMuted: Color(0xFF8E8E9A),
      track: Color(0xFF1C1C22),
      scrim: Color(0xFF000000),
      glass: Color(0xFF08080A),
      wave: GlassWavePalette(
        stops: [
          Color(0xFF000000),
          Color(0xFF020208),
          Color(0xFF06061A),
          Color(0xFF0B0A2E),
          Color(0xFF121044),
          Color(0xFF1A1658),
          Color(0xFF221C6A),
          Color(0xFF2A2278),
          Color(0xFF2E2A84),
        ],
        highlight: Color(0xFFDDE6FF),
        groove: Color(0xFF000000),
        highlightStrength: 0.8,
      ),
    ),
  );

  // -------------------------------------------------------------- Daylight
  static const daylight = AtlasThemeSpec(
    id: 'daylight',
    name: 'Daylight',
    description: 'Light surfaces with pastel glass, readable in sunlight',
    light: AtlasPalette(
      brightness: Brightness.light,
      background: Color(0xFFF6F7FB),
      surface: Color(0xFFFFFFFF),
      card: Color(0xFFFFFFFF),
      cardHigh: Color(0xFFE9ECF5),
      cardTop: Color(0xFFFFFFFF),
      cardBottom: Color(0xFFF1F3FA),
      tileTop: Color(0xFFFFFFFF),
      tileBottom: Color(0xFFF4F6FB),
      outline: Color(0xFFD3D8E6),
      hairline: Color(0x333A4A80),
      primary: Color(0xFF0B5CAD),
      secondary: Color(0xFF5B3FB0),
      tertiary: Color(0xFFA0306E),
      blue: Color(0xFF2D4FB8),
      onAccent: Color(0xFFFFFFFF),
      amber: Color(0xFF755000),
      danger: Color(0xFFB3261E),
      textPrimary: Color(0xFF11162A),
      textSecondary: Color(0xFF454C66),
      textMuted: Color(0xFF596079),
      track: Color(0xFFDDE1EE),
      scrim: Color(0xFFF8F9FD),
      glass: Color(0xFFFFFFFF),
      wave: GlassWavePalette(
        stops: [
          Color(0xFFD6E4FA),
          Color(0xFFDCDDFA),
          Color(0xFFE6D8F8),
          Color(0xFFF2D6F2),
          Color(0xFFFAD9E8),
          Color(0xFFFDE3DC),
          Color(0xFFFCEEDD),
        ],
        highlight: Color(0xFFFFFFFF),
        groove: Color(0xFF6A74B0),
        highlightStrength: 0.9,
        grooveStrength: 0.5,
      ),
    ),
  );
}

/// Resolves the brightness a theme is shown in.
Brightness resolveBrightness(
  AtlasThemeSpec spec,
  BrightnessPreference preference,
  Brightness platform,
) {
  final wanted = switch (preference) {
    BrightnessPreference.system => platform,
    BrightnessPreference.dark => Brightness.dark,
    BrightnessPreference.light => Brightness.light,
  };
  return spec.resolve(wanted).brightness;
}
