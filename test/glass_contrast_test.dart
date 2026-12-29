import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';
import 'package:radio_atlas/features/detail/frequency_detail_sheet.dart';
import 'package:radio_atlas/features/explore/explore_page.dart';
import 'package:radio_atlas/widgets/ui_kit.dart';
import 'package:radio_atlas/widgets/wave_background.dart';

import 'helpers/test_assets.dart';
import 'ui_polish_test.dart' show loadRealFonts;

double _luminance(Color c) {
  double channel(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

RenderParagraph _paragraph(WidgetTester tester, Finder finder) {
  RenderParagraph? result;
  void visit(RenderObject object) {
    if (result != null) return;
    if (object is RenderParagraph) {
      result = object;
      return;
    }
    object.visitChildren(visit);
  }

  visit(tester.renderObject(finder));
  return result!;
}

/// The effective colour of the first piece of text, including inherited style.
Color _foreground(InlineSpan span, [Color? inherited]) {
  final color = span.style?.color ?? inherited;
  if (span is TextSpan) {
    if (span.text != null && span.text!.isNotEmpty) return color!;
    for (final child in span.children ?? const <InlineSpan>[]) {
      if (child.toPlainText().isNotEmpty) return _foreground(child, color);
    }
  }
  return color!;
}

InlineSpan _hidden(InlineSpan span) {
  if (span is! TextSpan) return span;
  return TextSpan(
    text: span.text,
    style: (span.style ?? const TextStyle()).copyWith(color: Colors.transparent),
    children: span.children?.map(_hidden).toList(),
  );
}

const _shot = ValueKey('contrast-shot');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadRealFonts();
    await GlassShader.load();
  });
  tearDown(() {
    GlassShader.forceFallback = false;
    AppTheme.apply(AtlasThemeSpec.sunset.dark!);
  });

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

  for (final spec in AtlasThemeSpec.all) {
    for (final pref in [BrightnessPreference.dark, BrightnessPreference.light]) {
      if (pref == BrightnessPreference.dark && spec.dark == null) continue;
      if (pref == BrightnessPreference.light && spec.light == null) continue;
      final name = '${spec.id}-${pref.name}';

      testWidgets('WCAG AA glass text contrast: $name', (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(412, 892);
        addTearDown(tester.view.reset);
        final root = Directory.systemTemp.createTempSync('radio_atlas_contrast');
        addTearDown(() {
          if (root.existsSync()) root.deleteSync(recursive: true);
        });
        final db = AppDatabase.memory();
        addTearDown(db.close);
        final controller = AppController(await realServices(db, root, states: ['DE']));
        await controller.init();
        controller.setRegion(stateCode: 'DE');
        await controller.setBrightnessPreference(pref);
        await controller.setTheme(spec.id);

        final minima = <String, double>{};
        final failures = <String>[];

        // Remove only the glyphs, leaving their backing layers intact, then
        // measure every rendered pixel behind each piece of text.
        Future<void> measure(Map<String, Finder> targets) async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_shot));
          final paragraphs = targets.map((key, finder) => MapEntry(key, _paragraph(tester, finder)));
          final originals = {for (final e in paragraphs.entries) e.key: e.value.text};
          final foregrounds = {for (final e in paragraphs.entries) e.key: _foreground(e.value.text)};
          for (final e in paragraphs.entries) {
            e.value.text = _hidden(originals[e.key]!);
          }
          await tester.pump();
          late ByteData data;
          late int width;
          try {
            await tester.runAsync(() async {
              final image = await boundary.toImage();
              width = image.width;
              data = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
              image.dispose();
            });
          } finally {
            for (final e in paragraphs.entries) {
              e.value.text = originals[e.key]!;
            }
            await tester.pump();
          }

          for (final e in paragraphs.entries) {
            final p = e.value;
            final rect = MatrixUtils.transformRect(p.getTransformTo(boundary), Offset.zero & p.size);
            var minimum = double.infinity;
            var count = 0;
            for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
              for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
                final i = (y * width + x) * 4;
                final bg = Color.fromARGB(data.getUint8(i + 3), data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
                final fg = Color.alphaBlend(foregrounds[e.key]!, bg);
                minimum = math.min(minimum, _contrast(fg, bg));
                count++;
              }
            }
            expect(count, greaterThan(0), reason: '$name ${e.key}');
            minima[e.key] = math.min(minima[e.key] ?? double.infinity, minimum);
            if (minimum < 4.5) {
              failures.add('$name ${e.key}: ${minimum.toStringAsFixed(2)}:1');
            }
          }
        }

        try {
          await tester.pumpWidget(RepaintBoundary(
            key: _shot,
            child: ChangeNotifierProvider.value(value: controller, child: const RadioAtlasApp()),
          ));
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump(const Duration(milliseconds: 500));

          final explore = find.byType(ExplorePage);
          final exploreTargets = {
            'label': find.descendant(of: explore, matching: find.text('RADIO ATLAS')),
            'title': find.descendant(of: explore, matching: find.text('Explore')),
            'search': find.descendant(of: explore, matching: find.text('Agency, callsign, city or 155.34')),
          };
          await measure(exploreTargets);
          await tester.pump(const Duration(seconds: 9));
          await measure(exploreTargets);

          final palette = spec.resolve(pref == BrightnessPreference.light ? Brightness.light : Brightness.dark);
          for (final service in services) {
            final record = FrequencyRecord(
              frequencyHz: 155340000,
              mode: 'FMN',
              serviceType: service,
              stateCode: 'PA',
              countyName: 'Philadelphia',
              countyFips: '42101',
            );
            AppTheme.apply(palette);
            await tester.pumpWidget(RepaintBoundary(
              key: _shot,
              child: ChangeNotifierProvider.value(
                value: controller,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.build(palette),
                  home: Scaffold(
                    body: WaveGradientBackground(
                      child: FrequencyDetailSheet(record: record),
                    ),
                  ),
                ),
              ),
            ));
            await tester.pump(const Duration(milliseconds: 500));

            Finder chip(String label) => find.descendant(
                  of: find.descendant(
                    of: find.byType(FrequencyDetailSheet),
                    matching: find.byWidgetPredicate((w) => w is ServiceChip && w.label == label),
                  ),
                  matching: find.text(label),
                );
            await measure({
              'category': chip(service),
              if (service == services.first) ...{
                'mode': chip('FMN'),
                'location': chip('Philadelphia, PA'),
              },
            });
          }
        } finally {
          await tester.pumpWidget(const SizedBox());
        }

        // ignore: avoid_print
        print('CONTRAST $name: ${minima.entries.map((e) => '${e.key}=${e.value.toStringAsFixed(2)}').join(', ')}');
        expect(failures, isEmpty, reason: failures.join('\n'));
      });
    }
  }
}
