import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';
import 'package:radio_atlas/widgets/frequency_tile.dart';
import 'package:radio_atlas/widgets/ui_kit.dart';

import 'ui_polish_test.dart' show loadRealFonts;

double _contrast(Color a, Color b) {
  double channel(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  double lum(Color c) => 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  final la = lum(a);
  final lb = lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadRealFonts);
  tearDown(() => AppTheme.apply(AtlasThemeSpec.sunset.dark!));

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
    'Other', // Any unrecognized category uses the default grey.
  ];

  for (final spec in AtlasThemeSpec.all) {
    final palettes = <(String, AtlasPalette)>[
      if (spec.dark != null) ('${spec.id}-dark', spec.dark!),
      if (spec.light != null) ('${spec.id}-light', spec.light!),
    ];
    for (final (name, palette) in palettes) {
      testWidgets('rendered category chips meet WCAG AA: $name', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(412, 1800);
        addTearDown(tester.view.reset);
        AppTheme.apply(palette);
        const shot = ValueKey('chip-shot');

        await tester.pumpWidget(RepaintBoundary(
          key: shot,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(palette),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final service in services)
                      FrequencyTile(
                        record: FrequencyRecord(
                          frequencyHz: 155340000,
                          mode: 'FMN',
                          serviceType: service,
                          stateCode: 'PA',
                          countyName: 'Philadelphia',
                          countyFips: '42101',
                        ),
                        onTap: () {},
                      ),
                  ],
                ),
              ),
            ),
          ),
        ));
        await tester.pump();

        final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(shot));
        final failures = <String>[];
        final results = <String>[];
        final paragraphs = <RenderParagraph>[];
        final foregrounds = <Color>[];

        for (final service in services) {
          final tile = find.byWidgetPredicate((w) => w is FrequencyTile && w.record.serviceType == service);
          expect(tile, findsOneWidget);
          final chip = find.descendant(of: tile, matching: find.byType(ServiceChip));
          expect(chip, findsOneWidget);
          final text = find.descendant(of: chip, matching: find.text(service));
          final paragraph = tester.renderObject<RenderParagraph>(text);
          final fg = paragraph.text.style!.color!;
          paragraphs.add(paragraph);
          foregrounds.add(fg);

          // Use the decorations the widgets actually draw, and check the chip
          // backing everywhere along the tile gradient.
          final chipContainer = tester.widget<Container>(
            find.descendant(of: chip, matching: find.byType(Container)).first,
          );
          final chipBacking = (chipContainer.decoration! as BoxDecoration).color!;
          final ink = tester.widget<Ink>(find.descendant(of: tile, matching: find.byType(Ink)));
          final gradient = (ink.decoration! as BoxDecoration).gradient! as LinearGradient;

          var minimum = double.infinity;
          for (var i = 0; i <= 100; i++) {
            final tileColor = Color.lerp(gradient.colors.first, gradient.colors.last, i / 100)!;
            final bg = Color.alphaBlend(chipBacking, tileColor);
            minimum = math.min(minimum, _contrast(Color.alphaBlend(fg, bg), bg));
          }
          expect(fg, serviceColor(service));
          results.add('$service=${minimum.toStringAsFixed(2)}');
          if (minimum < 4.5) failures.add('$name $service gradient: ${minimum.toStringAsFixed(2)}:1');
        }

        // Hide the glyphs to measure the pixels actually rendered behind them.
        for (var i = 0; i < paragraphs.length; i++) {
          final original = paragraphs[i].text as TextSpan;
          paragraphs[i].text = TextSpan(
            text: original.text,
            children: original.children,
            style: (original.style ?? const TextStyle()).copyWith(color: Colors.transparent),
          );
        }
        await tester.pump();
        late ByteData data;
        late int width;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          width = image.width;
          data = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
          image.dispose();
        });

        final rendered = <String>[];
        for (var n = 0; n < paragraphs.length; n++) {
          final p = paragraphs[n];
          final rect = MatrixUtils.transformRect(p.getTransformTo(boundary), Offset.zero & p.size);
          var minimum = double.infinity;
          var count = 0;
          for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
            for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
              final i = (y * width + x) * 4;
              final bg = Color.fromARGB(
                data.getUint8(i + 3), data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
              minimum = math.min(minimum, _contrast(Color.alphaBlend(foregrounds[n], bg), bg));
              count++;
            }
          }
          expect(count, greaterThan(0), reason: '$name ${services[n]}');
          rendered.add('${services[n]}=${minimum.toStringAsFixed(2)}');
          if (minimum < 4.5) failures.add('$name ${services[n]} rendered: ${minimum.toStringAsFixed(2)}:1');
        }

        // ignore: avoid_print
        print('CHIPS $name gradient: ${results.join(', ')}');
        // ignore: avoid_print
        print('CHIPS $name rendered: ${rendered.join(', ')}');
        expect(failures, isEmpty, reason: failures.join('\n'));
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
