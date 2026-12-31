import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/core/csv.dart';
import 'package:radio_atlas/core/rf/repeater_info.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/catalog/bundled_catalog.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/catalog/catalog_update_service.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';
import 'package:radio_atlas/data/models/query_filter.dart';
import 'package:radio_atlas/data/presets/preset_generator.dart';
import 'package:radio_atlas/data/presets/preset_models.dart';
import 'package:radio_atlas/features/detail/frequency_detail_sheet.dart';
import 'package:radio_atlas/widgets/frequency_tile.dart';

import 'helpers/test_assets.dart';
import 'ui_polish_test.dart' show loadRealFonts;

FrequencyRecord repeater({
  String? tone,
  String? dpl,
  double hz = 146940000,
  double? input = 146340000,
  String source = 'HearHam',
  String notes = 'Repeater',
  String? call = 'W3RPT',
}) => FrequencyRecord(
  frequencyHz: hz,
  inputFrequencyHz: input,
  offsetHz: input == null ? null : input - hz,
  mode: 'FM',
  tone: tone,
  dpl: dpl,
  callsign: call,
  serviceType: 'Amateur/Ham',
  stateCode: 'PA',
  countyName: 'Centre County',
  countyFips: '42027',
  city: 'State College',
  latitude: 40.79,
  longitude: -77.86,
  source: source,
  notes: notes,
  packId: 'PA-42027',
);

double _contrast(Color a, Color b) {
  double channel(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  double lum(Color c) =>
      0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  final la = lum(a);
  final lb = lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('HearHam tone parsing and formatting', () {
    test('legacy single CTCSS tone reads as PL', () {
      final t = RepeaterTones.parse('100.0');
      expect(t.encode.single.value, '100.0');
      expect(t.decode, isEmpty);
      expect(t.cardLabel, 'PL 100.0 Hz');
    });

    test('legacy DPL reads as DCS', () {
      expect(RepeaterTones.parse('DPL 023').cardLabel, 'DCS 023');
      expect(RepeaterTones.parse(null, dpl: '31').cardLabel, 'DCS 031');
    });

    test('different encode and decode tones show TX / RX', () {
      final t = RepeaterTones.parse('88.5|123.0');
      expect(t.encode.single.value, '88.5');
      expect(t.decode.single.value, '123.0');
      expect(t.split, isTrue);
      expect(t.cardLabel, 'TX 88.5 / RX 123.0');
      expect(t.uplinkTone!.value, '123.0');
      expect(t.downlinkTone!.value, '88.5');
    });

    test('decode-only tone', () {
      final t = RepeaterTones.parse('|100.0');
      expect(t.encode, isEmpty);
      expect(t.cardLabel, 'TX — / RX 100.0');
      expect(t.uplinkTone!.value, '100.0');
    });

    test('DCS pairs and colour codes', () {
      expect(
        RepeaterTones.parse('DPL 365|DPL 364').cardLabel,
        'TX DCS 365 / RX DCS 364',
      );
      final cc = RepeaterTones.parse('CC 1');
      expect(cc.hasTone, isFalse);
      expect(cc.cardLabel, 'CC 1');
      final mixed = RepeaterTones.parse('100.0;NAC 293/CC 7');
      expect(mixed.cardLabel, 'PL 100.0 Hz');
      expect(mixed.access.map((c) => c.label), ['NAC 293', 'CC 7']);
    });

    test('multiple tones on one side', () {
      expect(
        RepeaterTones.parse('77.0/141.3').cardLabel,
        'PL 77.0 Hz / PL 141.3 Hz',
      );
    });

    test('offset labels', () {
      expect(RepeaterInfo.offsetLabel(repeater()), '\u22120.600 MHz');
      expect(
        RepeaterInfo.offsetLabel(repeater(hz: 447000000, input: 452000000)),
        '+5.000 MHz',
      );
      expect(
        RepeaterInfo.offsetLabel(repeater(input: null, notes: 'Node')),
        'Simplex',
      );
      expect(
        RepeaterInfo.offsetLabel(
          repeater(input: null, source: 'FCC ULS', notes: 'Base'),
        ),
        isNull,
      );
    });

    test('repeater detection', () {
      expect(RepeaterInfo.isRepeater(repeater()), isTrue);
      expect(
        RepeaterInfo.isRepeater(
          repeater(source: 'FCC ULS', notes: 'Repeater, trunked'),
        ),
        isTrue,
      );
      expect(
        RepeaterInfo.isRepeater(repeater(source: 'FCC ULS', notes: 'Base')),
        isTrue,
      ); // duplex input
      expect(
        RepeaterInfo.isRepeater(
          repeater(source: 'FCC FM Query', notes: 'FM station', input: null),
        ),
        isFalse,
      );
    });
  });

  group('bundled catalog', () {
    late Directory dir;
    late AppDatabase db;

    setUpAll(() async {
      dir = Directory.systemTemp.createTempSync('radio_atlas_repeaters');
      final path = '${dir.path}/atlas.sqlite';
      AppDatabase.openFile(path).close();
      await CatalogSeeder.seedFile(
        path,
        readAsset('assets/catalog/catalog.json'),
        loadStateFile,
      );
      db = AppDatabase.openFile(path);
    });

    tearDownAll(() {
      db.close();
      dir.deleteSync(recursive: true);
    });

    int count(String where) =>
        db.raw
                .select('SELECT COUNT(*) AS n FROM frequencies WHERE $where')
                .first['n']
            as int;

    test('refreshed HearHam repeaters and tones are bundled', () {
      final index = CatalogIndex.parse(
        readAsset('assets/catalog/catalog.json'),
      );
      expect(index.version, '2026.12.30');
      expect(count("source = 'HearHam'"), 12449);
      expect(count("source = 'HearHam' AND notes LIKE 'Repeater%'"), 11497);
      expect(
        count(
          "source = 'HearHam' AND ${AppDatabase.toneSql.replaceAll('f.', '')}",
        ),
        9463,
      );
      expect(
        count(
          "source = 'HearHam' AND tone LIKE 'DPL%' OR source = 'HearHam' AND tone LIKE '%|DPL%'",
        ),
        greaterThan(100),
      );
      expect(count("source = 'HearHam' AND tone LIKE '%|%'"), 130);
      // Non-HearHam sources are unchanged.
      expect(count("source <> 'HearHam'"), 935087);
    });

    test('Repeaters filter lists every repeater without picking a county', () {
      final all = db.query(const FrequencyQuery(repeatersOnly: true, limit: 5));
      expect(all.total, greaterThan(12000));
      expect(all.items.every(RepeaterInfo.isRepeater), isTrue);
      final hh = db.query(
        const FrequencyQuery(
          repeatersOnly: true,
          serviceType: 'Amateur/Ham',
          limit: 5,
        ),
      );
      expect(hh.total, greaterThanOrEqualTo(12449));
      final pa = db.query(
        const FrequencyQuery(
          repeatersOnly: true,
          stateCode: 'PA',
          includeNationwide: false,
          limit: 500,
        ),
      );
      expect(pa.total, greaterThan(0));
      expect(pa.total, lessThan(all.total));
      expect(pa.items.every((r) => r.stateCode == 'PA'), isTrue);
      final tones = db.query(
        const FrequencyQuery(repeatersOnly: true, toneOnly: true, limit: 500),
      );
      expect(tones.total, greaterThan(9000));
      expect(tones.total, lessThan(all.total));
      expect(tones.items.every((r) => RepeaterTones.of(r).hasTone), isTrue);
      final none = db.query(const FrequencyQuery(limit: 1));
      expect(none.total, 947536);
    });

    test('upgrading from the previous catalog keeps favorites and imported rows', () async {
      // Small committed fixtures cut from the two catalog versions, so this
      // test needs neither git history nor a full catalog reload.
      const oldRoot = 'test/fixtures/catalog-upgrade/2026.12.20';
      const newRoot = 'test/fixtures/catalog-upgrade/2026.12.29';
      final oldIndex = CatalogIndex.parse(readAsset('$oldRoot/catalog.json'));
      final newJson = readAsset('$newRoot/catalog.json');
      final newIndex = CatalogIndex.parse(newJson);
      final bundled = CatalogIndex.parse(
        readAsset('assets/catalog/catalog.json'),
      );
      expect(oldIndex.version, '2026.12.20');
      expect(newIndex.version, '2026.12.29');
      expect(
        CatalogUpdateService.isNewer(bundled.version, newIndex.version),
        isTrue,
      );

      final upgradeDir = Directory.systemTemp.createTempSync(
        'radio_atlas_upgrade',
      );
      final dbPath = '${upgradeDir.path}/old.sqlite';
      await CatalogSeeder.seedFile(
        dbPath,
        readAsset('$oldRoot/catalog.json'),
        (code) async => File('$oldRoot/$code.bin').readAsBytesSync(),
      );
      final old = AppDatabase.openFile(dbPath);
      expect(old.getMeta(CatalogSeeder.versionKey), '2026.12.20');
      expect(old.frequencyCount(), 3);
      String? toneOf(AppDatabase db, String call, double hz) =>
          db.raw.select(
                "SELECT tone FROM frequencies WHERE source = 'HearHam' AND callsign = ? AND frequency_hz = ?",
                [call, hz],
              ).first['tone']
              as String?;
      expect(toneOf(old, 'KI4SWB', 442400000), '65.0');

      // A favorite on a bundled repeater, plus a user-imported channel.
      final fav = old
          .query(
            const FrequencyQuery(
              text: 'KI4SWB',
              repeatersOnly: true,
              limit: 50,
            ),
          )
          .items
          .firstWhere((r) => r.frequencyHz == 442400000);
      old.setFavorite(fav.id!, true);
      old.insertFrequencies([
        const FrequencyRecord(
          frequencyHz: 146520000,
          mode: 'FM',
          serviceType: 'Amateur/Ham',
          stateCode: 'PA',
          countyName: 'Centre County',
          countyFips: '42027',
          callsign: 'MYIMPORT',
          source: 'my file',
          packId: 'import-csv',
        ),
      ]);

      // Upgrade to the new catalog, the way the app does on launch.
      expect(CatalogSeeder.needsSeed(old, newIndex), isTrue);
      old.close();
      await CatalogSeeder.seedFile(
        dbPath,
        newJson,
        (code) async => File('$newRoot/$code.bin').readAsBytesSync(),
      );
      final upgraded = AppDatabase.openFile(dbPath);
      addTearDown(() {
        upgraded.close();
        upgradeDir.deleteSync(recursive: true);
      });

      expect(upgraded.getMeta(CatalogSeeder.versionKey), '2026.12.29');
      expect(CatalogSeeder.needsSeed(upgraded, bundled), isTrue);
      expect(CatalogSeeder.needsSeed(upgraded, newIndex), isFalse);
      // Bundled rows refreshed: changed tone, new row added, removed row gone.
      expect(toneOf(upgraded, 'KI4SWB', 442400000), 'DPL 065');
      expect(
        toneOf(upgraded, 'KI4SWB', 442400000),
        toneOf(db, 'KI4SWB', 442400000),
      );
      expect(toneOf(upgraded, 'KI4SWB', 147480000), '107.2');
      expect(
        upgraded.raw
            .select(
              "SELECT COUNT(*) AS n FROM frequencies WHERE callsign = 'KWI827'",
            )
            .first['n'],
        0,
      );
      expect(
        upgraded.raw
            .select(
              "SELECT COUNT(*) AS n FROM frequencies WHERE source = 'HearHam'",
            )
            .first['n'],
        2,
      );
      // Favorite kept on the refreshed bundled row.
      final favAfter = upgraded
          .query(
            const FrequencyQuery(
              text: 'KI4SWB',
              favoritesOnly: true,
              limit: 50,
            ),
          )
          .items
          .where((r) => r.frequencyHz == 442400000)
          .toList();
      expect(favAfter, hasLength(1));
      expect(favAfter.single.tone, 'DPL 065');
      // Imported custom row kept.
      final imported = upgraded
          .query(const FrequencyQuery(text: 'MYIMPORT', limit: 10))
          .items;
      expect(imported, hasLength(1));
      expect(imported.single.packId, 'import-csv');
      expect(imported.single.source, 'my file');
      expect(upgraded.frequencyCount(), 3 + 1);
      // Second start does not reload.
      expect(
        await CatalogSeeder.seed(
          upgraded,
          newIndex,
          (code) async => File('$newRoot/$code.bin').readAsBytesSync(),
        ),
        0,
      );
    });
  });

  group('CHIRP export', () {
    List<String> chirp(FrequencyRecord r) {
      final preset = PresetGenerator().generate(
        records: [r],
        options: const PresetOptions(
          format: PresetFormat.chirpCsv,
          bandFilter: PresetBandFilter.all,
          excludeOutOfBand: false,
          nameLength: 8,
        ),
      );
      return CsvCodecUtil.decode(preset.contents)[1];
    }

    test('split encode/decode tones map to downlink and uplink tones', () {
      final row = chirp(repeater(tone: '88.5|123.0'));
      expect(row[3], '-');
      expect(row[4], '0.600000');
      expect(row[5], 'Tone');
      expect(row[6], '123.0'); // rToneFreq: transmitted by the radio
      expect(row[7], '88.5'); // cToneFreq: tone squelch on receive
    });

    test('DCS tones export as DTCS', () {
      final row = chirp(repeater(tone: 'DPL 023'));
      expect(row[5], 'DTCS');
      expect(row[8], '023');
    });

    test(
      'W1KK mixed DCS downlink / CTCSS uplink exports as Cross Tone->DTCS',
      () {
        final row = chirp(
          repeater(
            tone: 'DPL 271|100.0',
            call: 'W1KK',
            hz: 927800000,
            input: 902062500,
          ),
        );
        expect(row[5], 'Cross');
        expect(
          row[6],
          '100.0',
        ); // rToneFreq: CTCSS the radio transmits (uplink)
        expect(row[10], '271'); // RxDtcsCode: DCS the radio receives (downlink)
        expect(row[9], 'NN');
        expect(row[11], 'Tone->DTCS');
      },
    );

    test('W1MRA mixed DCS downlink / CTCSS uplink with NAC exports as Cross Tone->DTCS', () {
      final row = chirp(
        repeater(
          tone: 'DPL 244|131.8;NAC 293',
          call: 'W1MRA',
          hz: 927700000,
          input: 902700000,
        ),
      );
      expect(row[5], 'Cross');
      expect(row[6], '131.8');
      expect(row[10], '244');
      expect(row[9], 'NN');
      expect(row[11], 'Tone->DTCS');
    });

    test('mixed CTCSS downlink / DCS uplink exports as Cross DTCS->Tone', () {
      final row = chirp(repeater(tone: '100.0|DPL 023'));
      expect(row[5], 'Cross');
      expect(row[7], '100.0'); // cToneFreq: CTCSS the radio receives (downlink)
      expect(row[8], '023'); // DtcsCode: DCS the radio transmits (uplink)
      expect(row[9], 'NN');
      expect(row[11], 'DTCS->Tone');
    });

    test('legacy CTCSS export is unchanged', () {
      final row = chirp(repeater(tone: '100.0'));
      expect(row[5], 'Tone');
      expect(row[6], '100.0');
      expect(row[7], '100.0');
    });
  });

  group('widgets', () {
    setUpAll(loadRealFonts);
    setUp(() {
      TestWidgetsFlutterBinding
          .instance
          .platformDispatcher
          .accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
    });
    tearDown(() {
      TestWidgetsFlutterBinding.instance.platformDispatcher
          .clearAccessibilityFeaturesTestValue();
      AppTheme.apply(AtlasThemeSpec.sunset.dark!);
    });

    testWidgets('repeater list card shows offset and PL tone', (tester) async {
      AppTheme.apply(AtlasThemeSpec.sunset.dark!);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AtlasThemeSpec.sunset.dark!),
          home: Scaffold(
            body: Column(
              children: [
                FrequencyTile(
                  record: repeater(tone: '100.0'),
                  onTap: () {},
                ),
                FrequencyTile(
                  record: repeater(
                    tone: '88.5|123.0',
                    hz: 447000000,
                    input: 452000000,
                  ),
                  onTap: () {},
                ),
                FrequencyTile(
                  record: repeater(tone: 'DPL 023'),
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Offset \u22120.600 MHz'), findsNWidgets(2));
      expect(find.text('Offset +5.000 MHz'), findsOneWidget);
      expect(find.text('PL 100.0 Hz'), findsOneWidget);
      expect(find.text('TX 88.5 / RX 123.0'), findsOneWidget);
      expect(find.text('DCS 023'), findsOneWidget);
    });

    testWidgets('detail sheet breaks down repeater offset and tones', (
      tester,
    ) async {
      final root = Directory.systemTemp.createTempSync('radio_atlas_detail');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final db = AppDatabase.memory();
      final services = await realServices(db, root);
      final controller = AppController(services);
      await controller.init();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: controller,
          child: MaterialApp(
            theme: AppTheme.build(AtlasThemeSpec.sunset.dark!),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showFrequencyDetail(
                    context,
                    repeater(tone: '88.5|123.0;CC 1'),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('REPEATER'), findsOneWidget);
      expect(find.text('146.3400 MHz'), findsWidgets);
      expect(find.text('\u22120.600 MHz'), findsOneWidget);
      expect(find.text('88.5 Hz CTCSS'), findsOneWidget);
      expect(find.text('123.0 Hz CTCSS'), findsOneWidget);
      expect(find.text('CC 1'), findsOneWidget);
      expect(find.text('HearHam.com repeater directory'), findsOneWidget);
      db.close();
    });

    testWidgets('Explore Repeaters filter lists repeaters across the US', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 900);
      addTearDown(tester.view.reset);
      final root = Directory.systemTemp.createTempSync('radio_atlas_explore');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final db = AppDatabase.memory();
      final services = await realServices(db, root, states: ['DE', 'PA']);
      final controller = AppController(services);
      await controller.init();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: controller,
          child: const RadioAtlasApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final before = controller.total;
      expect(find.byKey(const ValueKey('filters-button')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('filters-button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('filter-repeaters-menu')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('filters-done')));
      await tester.pumpAndSettle();
      controller.updateFilter(
        controller.filter.withRepeaterFilter(RepeaterFilter.repeatersOnly),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.filter.repeatersOnly, isTrue);
      expect(controller.total, lessThan(before));
      expect(controller.page.every(RepeaterInfo.isRepeater), isTrue);
      expect(find.text('repeaters'), findsOneWidget);
      expect(find.byKey(const ValueKey('repeater-offset')), findsWidgets);
      final repeaters = controller.total;
      controller.updateFilter(
        controller.filter.withRepeaterFilter(RepeaterFilter.repeatersWithTone),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.filter.toneOnly, isTrue);
      expect(controller.total, lessThanOrEqualTo(repeaters));
      expect(controller.page.every((r) => RepeaterTones.of(r).hasTone), isTrue);

      await tester.tap(find.text('Map'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('atlas-filter-bar')), findsOneWidget);
      expect(controller.filter.repeatersOnly, isTrue);
      db.close();
    });

    for (final spec in AtlasThemeSpec.all) {
      for (final (name, palette) in <(String, AtlasPalette)?>[
        if (spec.dark != null) ('${spec.id}-dark', spec.dark!),
        if (spec.light != null) ('${spec.id}-light', spec.light!),
      ].whereType<(String, AtlasPalette)>()) {
        testWidgets('repeater offset and tone pills meet WCAG AA: $name', (
          tester,
        ) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(412, 900);
          addTearDown(tester.view.reset);
          AppTheme.apply(palette);
          const shot = ValueKey('repeater-shot');
          await tester.pumpWidget(
            RepaintBoundary(
              key: shot,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.build(palette),
                home: Scaffold(
                  body: Column(
                    children: [
                      FrequencyTile(
                        record: repeater(tone: '88.5|123.0'),
                        onTap: () {},
                      ),
                      FrequencyTile(record: repeater(tone: null), onTap: () {}),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          final image = await tester.runAsync(
            () => tester
                .renderObject<RenderRepaintBoundary>(find.byKey(shot))
                .toImage(),
          );
          final data = (await tester.runAsync(
            () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
          ))!;
          final w = image!.width;
          for (final label in [
            'Offset \u22120.600 MHz',
            'TX 88.5 / RX 123.0',
            'No PL tone listed',
          ]) {
            final rect = tester.getRect(find.text(label).first);
            // Most common colour inside the text box is its background; the
            // colour farthest from it in luminance is the glyph core.
            final counts = <int, int>{};
            final pixels = <Color>[];
            for (
              var y = rect.top.ceil() + 1;
              y < rect.bottom.floor() - 1;
              y++
            ) {
              for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
                final i = (y * w + x) * 4;
                final c = Color.fromARGB(
                  255,
                  data.getUint8(i),
                  data.getUint8(i + 1),
                  data.getUint8(i + 2),
                );
                pixels.add(c);
                counts[c.toARGB32()] = (counts[c.toARGB32()] ?? 0) + 1;
              }
            }
            final bgValue = counts.entries
                .reduce((a, b) => a.value >= b.value ? a : b)
                .key;
            final bg = Color(bgValue);
            var best = 1.0;
            for (final c in pixels) {
              best = math.max(best, _contrast(c, bg));
            }
            expect(best, greaterThanOrEqualTo(4.5), reason: '$label on $name');
          }
        });
      }
    }
  });
}
