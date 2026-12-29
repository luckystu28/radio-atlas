import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/packs/map_style.dart';
import 'package:radio_atlas/features/settings/appearance_section.dart';
import 'package:radio_atlas/widgets/frequency_tile.dart';
import 'package:radio_atlas/widgets/wave_background.dart';

import 'helpers/test_assets.dart';
import 'ui_polish_test.dart' show loadRealFonts, phone, framed;

double _lum(Color c) {
  double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double contrast(Color a, Color b) {
  final la = _lum(a);
  final lb = _lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

List<(String, AtlasPalette)> allPalettes() => [
      for (final spec in AtlasThemeSpec.all) ...[
        if (spec.dark != null) ('${spec.id}-dark', spec.dark!),
        if (spec.light != null) ('${spec.id}-light', spec.light!),
      ],
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadRealFonts);
  tearDown(() => AppTheme.apply(AtlasThemeSpec.sunset.dark!));

  test('six themes, with light variants for Sunset and Aqua', () {
    expect(AtlasThemeSpec.all.map((t) => t.name), [
      'Sunset Glass',
      'Aqua Glass',
      'Midnight Violet',
      'Ember',
      'AMOLED Black',
      'Daylight',
    ]);
    expect(AtlasThemeSpec.sunset.hasBoth, isTrue);
    expect(AtlasThemeSpec.aqua.hasBoth, isTrue);
    expect(AtlasThemeSpec.amoled.light, isNull);
    expect(AtlasThemeSpec.byId('nope').id, 'sunset');
  });

  test('brightness preference resolves per theme', () {
    expect(resolveBrightness(AtlasThemeSpec.sunset, BrightnessPreference.system, Brightness.light), Brightness.light);
    expect(resolveBrightness(AtlasThemeSpec.sunset, BrightnessPreference.dark, Brightness.light), Brightness.dark);
    expect(resolveBrightness(AtlasThemeSpec.amoled, BrightnessPreference.light, Brightness.light), Brightness.dark);
    expect(resolveBrightness(AtlasThemeSpec.daylight, BrightnessPreference.dark, Brightness.dark), Brightness.light);
  });

  test('every palette builds a theme and meets WCAG AA for text', () {
    for (final (name, p) in allPalettes()) {
      final theme = AppTheme.build(p);
      expect(theme.brightness, p.brightness, reason: name);
      expect(theme.scaffoldBackgroundColor, p.background, reason: name);
      for (final bg in [p.background, p.surface, p.card, p.cardHigh]) {
        expect(contrast(p.textPrimary, bg), greaterThanOrEqualTo(4.5), reason: '$name primary text');
        expect(contrast(p.textSecondary, bg), greaterThanOrEqualTo(4.5), reason: '$name secondary text');
      }
      expect(contrast(p.textMuted, p.card), greaterThanOrEqualTo(3.0), reason: '$name muted text');
      expect(contrast(p.primary, p.card), greaterThanOrEqualTo(3.0), reason: '$name accent on card');
      expect(contrast(p.onAccent, p.primary), greaterThanOrEqualTo(3.0), reason: '$name on-accent');
      expect(p.wave.stops.length, lessThanOrEqualTo(16), reason: name);
    }
    expect(AtlasThemeSpec.amoled.dark!.background, const Color(0xFF000000));
  });

  test('service chips meet WCAG AA in every theme and brightness', () {
    const services = [
      'Public Safety',
      'Amateur/Ham',
      'Broadcast FM/AM',
      'GMRS/FRS',
      'Aviation',
      'Marine',
      'NOAA Weather',
      'Business/Industrial',
      'CB/MURS',
      'Other',
    ];
    final failures = <String>[];
    for (final (name, p) in allPalettes()) {
      AppTheme.apply(p);
      for (final s in services) {
        // Check the chip's 14% tint across the whole frequency-tile gradient,
        // as well as on the card.
        final c = serviceColor(s);
        var minimum = double.infinity;
        final backings = [
          p.card,
          for (var i = 0; i <= 100; i++) Color.lerp(p.tileTop, p.tileBottom, i / 100)!,
        ];
        for (final backing in backings) {
          final bg = Color.alphaBlend(c.withValues(alpha: 0.14), backing);
          minimum = math.min(minimum, contrast(Color.alphaBlend(c, bg), bg));
        }
        if (minimum < 4.5) failures.add('$name $s: ${minimum.toStringAsFixed(2)}:1');
      }
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
  });

  testWidgets('glass wave renders with the shader and honours reduced motion', (tester) async {
    await GlassShader.load();
    expect(GlassShader.available, isTrue, reason: 'shader should load in tests');
    await tester.pumpWidget(
      const MaterialApp(
        home: WaveGradientBackground(child: SizedBox(width: 300, height: 200)),
      ),
    );
    CustomPaint paint() => tester.widget<CustomPaint>(
          find.descendant(of: find.byType(GlassWave), matching: find.byType(CustomPaint)).first,
        );
    expect(paint().painter, isA<ShaderGlassPainter>());
    final shader = paint().painter! as ShaderGlassPainter;
    expect(shader.still, isFalse);
    final before = shader.animation.value;
    await tester.pump(const Duration(seconds: 2));
    expect(shader.animation.value, isNot(before));

    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: WaveGradientBackground(child: SizedBox(width: 300, height: 200)),
        ),
      ),
    );
    await tester.pump();
    expect((paint().painter! as ShaderGlassPainter).still, isTrue);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('painter fallback draws the fluted glass', (tester) async {
    GlassShader.forceFallback = true;
    addTearDown(() => GlassShader.forceFallback = false);
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: WaveGradientBackground(child: SizedBox(width: 300, height: 200)),
        ),
      ),
    );
    final paint = tester.widget<CustomPaint>(
      find.descendant(of: find.byType(GlassWave), matching: find.byType(CustomPaint)).first,
    );
    expect(paint.painter, isA<FlutedGlassPainter>());
    expect(tester.takeException(), isNull);
  });

  testWidgets('ridge width adapts to the panel width', (tester) async {
    expect(ridgeWidthFor(412), closeTo(412 / 5.5, 0.001));
    expect(ridgeWidthFor(120), 30);
    expect(ridgeWidthFor(1600), 100);
  });

  testWidgets('theme picker switches theme instantly and persists it, keeping the Topo map default', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final root = Directory.systemTemp.createTempSync('radio_atlas_theme');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final db = AppDatabase.memory();
    final controller = AppController(await realServices(db, root, states: ['PA']));
    await controller.init();
    expect(controller.themeId, 'sunset');
    expect(controller.mapStyle, MapStyle.topo);
    expect((await SharedPreferences.getInstance()).getString('map_style'), isNull);

    phone(tester);
    await tester.pumpWidget(
      framed(ChangeNotifierProvider.value(value: controller, child: const RadioAtlasApp())),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Import & Settings'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AppearanceSection), findsOneWidget);
    expect(find.byType(GlassWavePreview), findsNWidgets(AtlasThemeSpec.all.length));

    await tester.tap(find.text('Daylight'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.themeId, 'daylight');
    expect(AppTheme.palette.brightness, Brightness.light);
    expect(controller.mapStyle, MapStyle.topo);
    final scaffold = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(scaffold.theme!.brightness, Brightness.light);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_id'), 'daylight');

    await tester.tap(find.text('Follow system'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(prefs.getString('brightness_pref'), 'system');
    await tester.tap(find.text('Always dark'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // Daylight has no dark variant, so it stays light.
    expect(AppTheme.palette.brightness, Brightness.light);
    expect(prefs.getString('brightness_pref'), 'dark');

    await tester.tap(find.text('Aqua Glass'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.themeId, 'aqua');
    expect(AppTheme.palette.brightness, Brightness.dark);
    expect(controller.mapStyle, MapStyle.topo);

    await tester.tap(find.text('Always light'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(AppTheme.palette.brightness, Brightness.light);

    expect(controller.mapStyle, MapStyle.topo);
    expect(prefs.getString('map_style'), isNull);

    // Reload from preferences.
    final again = AppController(await realServices(AppDatabase.memory(), root, states: ['PA']));
    await again.init();
    expect(again.themeId, 'aqua');
    expect(again.brightnessPreference, BrightnessPreference.light);
    expect(again.mapStyle, MapStyle.topo);

    // Explicit choices survive theme changes and reloads.
    await controller.setMapStyle(MapStyle.street);
    await controller.setTheme('ember');
    await controller.setTheme('daylight');
    expect(controller.mapStyle, MapStyle.street);
    final chosen = AppController(await realServices(AppDatabase.memory(), root, states: ['PA']));
    await chosen.init();
    expect(chosen.mapStyle, MapStyle.street);

    await tester.pumpWidget(const SizedBox());
    db.close();
  });

  testWidgets('key screens render in every theme without overflow', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final root = Directory.systemTemp.createTempSync('radio_atlas_themes');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final db = AppDatabase.memory();
    final controller = AppController(await realServices(db, root, states: ['PA']));
    await controller.init();
    controller.setRegion(stateCode: 'PA');

    for (final spec in AtlasThemeSpec.all) {
      for (final pref in [BrightnessPreference.dark, BrightnessPreference.light]) {
        await controller.setBrightnessPreference(pref);
        await controller.setTheme(spec.id);
        final tag = '${spec.id}-${pref.name}';
        phone(tester, size: pref == BrightnessPreference.light ? const Size(320, 640) : const Size(412, 892),
            textScale: pref == BrightnessPreference.light ? 1.3 : 1);
        await tester.pumpWidget(
          framed(ChangeNotifierProvider.value(value: controller, child: const RadioAtlasApp())),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(FrequencyTile), findsWidgets, reason: tag);
        expect(tester.takeException(), isNull, reason: 'explore $tag');

        await tester.tap(find.byType(FrequencyTile).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull, reason: 'detail $tag');
        await tester.tapAt(const Offset(10, 10));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        for (final tab in ['Offline Packs', 'Import & Settings']) {
          await tester.tap(find.text(tab));
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull, reason: '$tab $tag');
        }
        await tester.tap(find.text('Explore'));
        await tester.pump(const Duration(milliseconds: 400));
      }
    }
    await tester.pumpWidget(const SizedBox());
    db.close();
  });
}
