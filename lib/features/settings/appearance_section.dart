import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/wave_background.dart';

/// Settings > Appearance: theme tiles with a live glass-wave preview and the
/// brightness preference.
class AppearanceSection extends StatelessWidget {
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final selected = controller.themeSpec;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 520 ? 3 : 2;
            const gap = 10.0;
            final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final spec in AtlasThemeSpec.all)
                  SizedBox(
                    width: width,
                    child: _ThemeTile(
                      spec: spec,
                      selected: spec.id == selected.id,
                      palette: spec.resolve(
                        resolveBrightness(
                          spec,
                          controller.brightnessPreference,
                          controller.platformBrightness,
                        ),
                      ),
                      onTap: () => controller.setTheme(spec.id),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Text(
          'Brightness',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<BrightnessPreference>(
          showSelectedIcon: false,
          segments: [
            for (final pref in BrightnessPreference.values)
              ButtonSegment(
                value: pref,
                label: Text(
                  pref.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                ),
              ),
          ],
          selected: {controller.brightnessPreference},
          onSelectionChanged: (values) => controller.setBrightnessPreference(values.first),
        ),
        const SizedBox(height: 6),
        Text(
          _brightnessNote(selected),
          style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
        ),
      ],
    );
  }

  static String _brightnessNote(AtlasThemeSpec spec) {
    if (spec.hasBoth) {
      return '${spec.name} has dark and light versions.';
    }
    return spec.dark != null
        ? '${spec.name} is always dark.'
        : '${spec.name} is always light.';
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.spec,
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final AtlasThemeSpec spec;
  final AtlasPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppTheme.radiusMd);
    return Semantics(
      button: true,
      selected: selected,
      label: '${spec.name} theme',
      excludeSemantics: true,
      child: Material(
        color: AppTheme.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? AppTheme.teal : AppTheme.hairline,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 92,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GlassWavePreview(palette: palette),
                    // Mini UI hint: a card and an accent pill in the theme colours.
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: Row(
                        children: [
                          Expanded(
                            child: Container(
                              height: 22,
                              decoration: BoxDecoration(
                                color: palette.card.withValues(alpha: 0.82),
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(color: palette.hairline),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              alignment: Alignment.centerLeft,
                              child: Container(
                                height: 4,
                                width: 36,
                                decoration: BoxDecoration(
                                  color: palette.textSecondary,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 26,
                            height: 22,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(99),
                              gradient: LinearGradient(
                                colors: [palette.primary, palette.secondary],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (selected)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: palette.primary,
                          ),
                          child: Icon(Icons.check_rounded, size: 16, color: palette.onAccent),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      spec.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      spec.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Static miniature of a palette's fluted-glass wave.
class GlassWavePreview extends StatelessWidget {
  const GlassWavePreview({super.key, required this.palette, this.scrim = false});

  final AtlasPalette palette;
  final bool scrim;

  @override
  Widget build(BuildContext context) {
    return GlassWave(
      animation: const AlwaysStoppedAnimation<double>(0),
      palette: palette,
      still: true,
      scrim: scrim,
    );
  }
}
