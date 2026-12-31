import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/catalog/catalog_update_service.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/db/city_query.dart';
import 'package:radio_atlas/data/models/query_filter.dart';
import 'package:radio_atlas/data/presets/preset_models.dart';
import 'package:radio_atlas/widgets/filter_bar.dart';

import 'helpers/test_assets.dart';
import 'ui_polish_test.dart' show loadRealFonts;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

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

  group('CityQueryParser', () {
    test('parses City, ST and City, State', () {
      final a = CityQueryParser.parse('Lancaster, PA');
      expect(a.queryText, 'Lancaster');
      expect(a.stateCode, 'PA');
      final b = CityQueryParser.parse('Lancaster, Pennsylvania');
      expect(b.queryText, 'Lancaster');
      expect(b.stateCode, 'PA');
      final c = CityQueryParser.parse('Lancaster');
      expect(c.queryText, 'Lancaster');
      expect(c.stateCode, isNull);
    });

    test('toFtsMatch strips commas safely', () {
      expect(
        CityQueryParser.toFtsMatch('Lancaster, PA'),
        contains('Lancaster'),
      );
      expect(CityQueryParser.toFtsMatch('Lancaster, PA'), isNot(contains(',')));
    });
  });

  group('FrequencyQuery filter model', () {
    test('activeFilterCount and resetFilters', () {
      var q = const FrequencyQuery(
        serviceType: 'Amateur/Ham',
        repeatersOnly: true,
        toneOnly: true,
        minHz: 144e6,
        maxHz: 148e6,
        hardwareProfile: HardwareProfile.analogFmHandheld,
        signalMode: SignalModeFilter.fm,
        favoritesOnly: true,
      );
      expect(q.activeFilterCount, greaterThanOrEqualTo(5));
      expect(q.repeaterFilter, RepeaterFilter.repeatersWithTone);
      q = q.resetFilters();
      expect(q.serviceType, isNull);
      expect(q.repeatersOnly, isFalse);
      expect(q.toneOnly, isFalse);
      expect(q.minHz, isNull);
      expect(q.hardwareProfile, isNull);
      expect(q.signalMode, isNull);
      expect(q.favoritesOnly, isFalse);
      expect(q.activeFilterCount, 0);
    });

    test('withRepeaterFilter cycles All / Repeaters / With PL', () {
      var q = const FrequencyQuery();
      q = q.withRepeaterFilter(RepeaterFilter.repeatersOnly);
      expect(q.repeatersOnly, isTrue);
      expect(q.toneOnly, isFalse);
      q = q.withRepeaterFilter(RepeaterFilter.repeatersWithTone);
      expect(q.toneOnly, isTrue);
      q = q.withRepeaterFilter(RepeaterFilter.all);
      expect(q.repeatersOnly, isFalse);
    });
  });

  group('City search against real catalog', () {
    late AppDatabase db;
    late Directory root;

    setUp(() async {
      root = Directory.systemTemp.createTempSync('radio_atlas_city');
      db = AppDatabase.memory();
      final services = await realServices(db, root, states: ['PA', 'DE']);
      // realServices seeds db
      expect(services.db.frequencyCount(), greaterThan(100));
    });
    tearDown(() {
      db.close();
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('"Lancaster" finds PA city/county channels offline', () {
      final page = db.query(
        const FrequencyQuery(text: 'Lancaster', limit: 200),
      );
      expect(page.total, greaterThan(0));
      expect(
        page.items.any(
          (r) =>
              (r.city ?? '').toLowerCase() == 'lancaster' ||
              r.countyName.toLowerCase().contains('lancaster'),
        ),
        isTrue,
      );
    });

    test('"Lancaster, PA" scopes to Pennsylvania', () {
      final page = db.query(
        const FrequencyQuery(
          text: 'Lancaster, PA',
          limit: 200,
          includeNationwide: false,
        ),
      );
      expect(page.total, greaterThan(0));
      expect(
        page.items.every((r) => r.stateCode == 'PA' || r.stateCode == 'US'),
        isTrue,
      );
      expect(
        page.items.any(
          (r) =>
              (r.city ?? '').toLowerCase() == 'lancaster' ||
              r.countyName.toLowerCase().contains('lancaster'),
        ),
        isTrue,
      );
      // Should include at least one repeater in Lancaster, PA
      final repeaters = db.query(
        const FrequencyQuery(
          text: 'Lancaster, PA',
          repeatersOnly: true,
          includeNationwide: false,
          limit: 100,
        ),
      );
      expect(repeaters.total, greaterThan(0));
    });
  });

  group('Dropdown filters against real catalog', () {
    late AppDatabase db;
    late Directory root;

    setUp(() async {
      root = Directory.systemTemp.createTempSync('radio_atlas_filters');
      db = AppDatabase.memory();
      await realServices(db, root, states: ['PA', 'DE']);
    });
    tearDown(() {
      db.close();
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('Service / Category filter', () {
      final all = db.count();
      final ham = db.count(const FrequencyQuery(serviceType: 'Amateur/Ham'));
      expect(ham, greaterThan(0));
      expect(ham, lessThan(all));
    });

    test('Repeaters only and Repeaters with PL tone', () {
      final reps = db.count(const FrequencyQuery(repeatersOnly: true));
      final withTone = db.count(
        const FrequencyQuery(repeatersOnly: true, toneOnly: true),
      );
      expect(reps, greaterThan(0));
      expect(withTone, greaterThan(0));
      expect(withTone, lessThanOrEqualTo(reps));
    });

    test('Frequency range min/max + quick bands', () {
      final vhf = db.count(
        FrequencyQuery(
          minHz: FrequencyBandPreset.vhf.minHz,
          maxHz: FrequencyBandPreset.vhf.maxHz,
        ),
      );
      final uhf = db.count(
        FrequencyQuery(
          minHz: FrequencyBandPreset.uhf.minHz,
          maxHz: FrequencyBandPreset.uhf.maxHz,
        ),
      );
      expect(vhf, greaterThan(0));
      expect(uhf, greaterThan(0));
    });

    test('Hardware profiles match realistic catalog scopes', () {
      final gmrsHw = db.count(
        const FrequencyQuery(hardwareProfile: HardwareProfile.gmrsFrs),
      );
      final gmrsSvc = db.count(const FrequencyQuery(serviceType: 'GMRS/FRS'));
      expect(gmrsHw, gmrsSvc);
      expect(gmrsHw, inInclusiveRange(20, 40));
      final marineHw = db.count(
        const FrequencyQuery(hardwareProfile: HardwareProfile.marineVhf),
      );
      final marineSvc = db.count(const FrequencyQuery(serviceType: 'Marine'));
      expect(marineHw, marineSvc);
      expect(marineHw, greaterThan(50));
      expect(marineHw, lessThan(5000));
      expect(
        db.count(
          const FrequencyQuery(
            hardwareProfile: HardwareProfile.analogFmHandheld,
          ),
        ),
        greaterThan(100),
      );
      expect(
        db.count(
          const FrequencyQuery(
            hardwareProfile: HardwareProfile.digitalP25Scanner,
          ),
        ),
        greaterThan(100),
      );
      expect(
        db.count(
          const FrequencyQuery(hardwareProfile: HardwareProfile.airbandAm),
        ),
        greaterThan(10),
      );
    });

    test('Signal modes', () {
      expect(
        db.count(const FrequencyQuery(signalMode: SignalModeFilter.fm)),
        greaterThan(0),
      );
      expect(
        db.count(const FrequencyQuery(signalMode: SignalModeFilter.p25)),
        greaterThan(0),
      );
      expect(
        db.count(const FrequencyQuery(signalMode: SignalModeFilter.dmr)),
        greaterThan(0),
      );
    });
  });

  group('CatalogUpdateService', () {
    test('isNewer compares dotted versions', () {
      expect(CatalogUpdateService.isNewer('2026.12.29', '2026.12.20'), isTrue);
      expect(CatalogUpdateService.isNewer('2026.12.20', '2026.12.29'), isFalse);
      expect(CatalogUpdateService.isNewer('2026.12.29', '2026.12.29'), isFalse);
      expect(CatalogUpdateService.isNewer('1.2.10', '1.2.9'), isTrue);
    });

    test('Strict Offline Mode blocks HTTP with zero outbound calls', () async {
      final root = Directory.systemTemp.createTempSync('radio_atlas_upd_off');
      addTearDown(() => root.deleteSync(recursive: true));
      final db = AppDatabase.memory();
      addTearDown(db.close);
      db.setMeta(CatalogSeeder.versionKey, '2026.12.20');
      var httpCalls = 0;
      final client = MockClient((request) async {
        httpCalls++;
        return http.Response('nope', 500);
      });
      final gate = NetworkGate(strictOffline: true);
      final service = CatalogUpdateService(
        db: db,
        networkGate: gate,
        rootDir: root,
        httpClient: client,
      );
      final result = await service.checkAndApply();
      expect(result.outcome, CatalogUpdateOutcome.blockedOffline);
      expect(httpCalls, 0);
      expect(gate.allowedRequests, 0);
    });

    test('same or older version is a no-op', () async {
      final root = Directory.systemTemp.createTempSync('radio_atlas_upd_same');
      addTearDown(() => root.deleteSync(recursive: true));
      final db = AppDatabase.memory();
      addTearDown(db.close);
      db.setMeta(CatalogSeeder.versionKey, '2026.12.29');
      var httpCalls = 0;
      final client = MockClient((request) async {
        httpCalls++;
        return http.Response(
          jsonEncode({
            'catalog_version': '2026.12.20',
            'pack_url': 'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/catalog-pack.zip',
            'sha256': 'abc',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final service = CatalogUpdateService(
        db: db,
        networkGate: NetworkGate(),
        rootDir: root,
        httpClient: client,
      );
      final result = await service.checkAndApply();
      expect(result.outcome, CatalogUpdateOutcome.upToDate);
      expect(httpCalls, 1); // manifest only
    });

    test('404 manifest reports up to date with installed version', () async {
      final root = Directory.systemTemp.createTempSync('radio_atlas_upd_404');
      addTearDown(() => root.deleteSync(recursive: true));
      final db = AppDatabase.memory();
      addTearDown(db.close);
      db.setMeta(CatalogSeeder.versionKey, '2026.12.30');
      final client = MockClient(
        (request) async => http.Response('missing', 404),
      );
      final service = CatalogUpdateService(
        db: db,
        networkGate: NetworkGate(),
        rootDir: root,
        httpClient: client,
      );
      final result = await service.checkAndApply();
      expect(result.outcome, CatalogUpdateOutcome.upToDate);
      expect(result.localVersion, '2026.12.30');
      expect(result.message, contains('No newer catalog available'));
      expect(result.message, contains('2026.12.30'));
    });

    test(
      'network failure and HTTP 500 fail silently with error message',
      () async {
        final root = Directory.systemTemp.createTempSync('radio_atlas_upd_net');
        addTearDown(() => root.deleteSync(recursive: true));
        final db = AppDatabase.memory();
        addTearDown(db.close);
        db.setMeta(CatalogSeeder.versionKey, '2026.12.30');

        final errClient = MockClient(
          (request) async => throw const SocketException('DNS lookup failed'),
        );
        final netRes = await CatalogUpdateService(
          db: db,
          networkGate: NetworkGate(),
          rootDir: root,
          httpClient: errClient,
        ).checkAndApply();
        expect(netRes.outcome, CatalogUpdateOutcome.failedSilently);
        expect(netRes.message, contains('Network error'));

        final http500 = MockClient(
          (request) async => http.Response('boom', 500),
        );
        final srvRes = await CatalogUpdateService(
          db: db,
          networkGate: NetworkGate(),
          rootDir: root,
          httpClient: http500,
        ).checkAndApply();
        expect(srvRes.outcome, CatalogUpdateOutcome.failedSilently);
        expect(srvRes.message, contains('HTTP 500'));
      },
    );

    test('up to date (same version) reports installed version', () async {
      final root = Directory.systemTemp.createTempSync('radio_atlas_upd_eq');
      addTearDown(() => root.deleteSync(recursive: true));
      final db = AppDatabase.memory();
      addTearDown(db.close);
      db.setMeta(CatalogSeeder.versionKey, '2026.12.30');
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'catalog_version': '2026.12.30',
            'pack_url': 'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/catalog-pack.zip',
            'sha256': 'deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final result = await CatalogUpdateService(
        db: db,
        networkGate: NetworkGate(),
        rootDir: root,
        httpClient: client,
      ).checkAndApply();
      expect(result.outcome, CatalogUpdateOutcome.upToDate);
      expect(result.message, contains('2026.12.30'));
    });

    test('bad checksum fails silently without applying', () async {
      final root = Directory.systemTemp.createTempSync('radio_atlas_upd_sha');
      addTearDown(() => root.deleteSync(recursive: true));
      final db = AppDatabase.memory();
      addTearDown(db.close);
      db.setMeta(CatalogSeeder.versionKey, '2026.12.20');
      final client = MockClient((request) async {
        if (request.url.path.endsWith('manifest.json')) {
          return http.Response(
            jsonEncode({
              'catalog_version': '2026.12.30',
              'pack_url': 'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/catalog-pack.zip',
              'sha256': 'deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response.bytes(Uint8List.fromList([1, 2, 3, 4]), 200);
      });
      final service = CatalogUpdateService(
        db: db,
        networkGate: NetworkGate(),
        rootDir: root,
        httpClient: client,
      );
      final result = await service.checkAndApply();
      expect(result.outcome, CatalogUpdateOutcome.failedSilently);
      expect(result.message, contains('SHA-256'));
      expect(db.getMeta(CatalogSeeder.versionKey), '2026.12.20');
    });
  });

  group('widgets: Presets tab + filter bar', () {
    testWidgets('Presets is a top-level nav tab', (tester) async {
      final root = Directory.systemTemp.createTempSync(
        'radio_atlas_presets_tab',
      );
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final db = AppDatabase.memory();
      final controller = AppController(
        await realServices(db, root, states: ['DE']),
      );
      await controller.init();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: controller,
          child: const RadioAtlasApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Explore'), findsWidgets);
      expect(find.text('Map'), findsOneWidget);
      expect(find.text('Presets'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);

      await tester.tap(find.text('Presets'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('Radio Presets'), findsOneWidget);
      expect(
        find.byType(DropdownButtonFormField<PresetSourceKind>),
        findsWidgets,
      );
      db.close();
    });

    testWidgets('dropdown filter bar replaces pills; badge + Reset work', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 900);
      addTearDown(tester.view.reset);
      final root = Directory.systemTemp.createTempSync('radio_atlas_filterbar');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final db = AppDatabase.memory();
      final controller = AppController(
        await realServices(db, root, states: ['DE', 'PA']),
      );
      await controller.init();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: controller,
          child: const RadioAtlasApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('atlas-filter-bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('filters-button')), findsOneWidget);
      // The individual controls moved into the Filters sheet.
      expect(find.byKey(const ValueKey('filter-service')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('filters-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('filters-sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('filter-service')), findsOneWidget);
      final sheetScroll = find
          .descendant(
            of: find.byKey(const ValueKey('filters-sheet')),
            matching: find.byType(Scrollable),
          )
          .first;
      // The multi-select groups make the sheet longer, so scroll to each row.
      for (final key in [
        'filter-repeaters-menu',
        'band-vhf',
        'filter-min-mhz',
      ]) {
        await tester.scrollUntilVisible(
          find.byKey(ValueKey(key)),
          200,
          scrollable: sheetScroll,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('filter-signal-mode')),
        200,
        scrollable: sheetScroll,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('filter-hardware')), findsOneWidget);
      expect(find.byKey(const ValueKey('filter-signal-mode')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('filters-done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('filter-count-badge')), findsNothing);

      // Drive filters via shared controller (Explore/Map sync) and verify badge/Reset UI.
      controller.updateFilter(
        controller.filter.withRepeaterFilter(RepeaterFilter.repeatersOnly),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(controller.filter.repeatersOnly, isTrue);
      expect(find.byKey(const ValueKey('filter-count-badge')), findsOneWidget);
      expect(find.byKey(const ValueKey('filter-reset')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('filter-reset')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(controller.filter.repeatersOnly, isFalse);
      expect(controller.filter.activeFilterCount, 0);

      await tester.tap(find.text('Map'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byKey(const ValueKey('atlas-filter-bar')), findsOneWidget);
      db.close();
    });

    testWidgets('frequency range sheet applies band pick', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 900);
      addTearDown(tester.view.reset);
      final root = Directory.systemTemp.createTempSync('radio_atlas_freq');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final db = AppDatabase.memory();
      final controller = AppController(
        await realServices(db, root, states: ['DE']),
      );
      await controller.init();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: controller,
          child: const RadioAtlasApp(),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('filters-button')));
      await tester.pumpAndSettle();
      final bandScroll = find
          .descendant(
            of: find.byKey(const ValueKey('filters-sheet')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('band-vhf')),
        200,
        scrollable: bandScroll,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('band-vhf')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('band-vhf')));
      await tester.tap(find.byKey(const ValueKey('band-vhf')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('filters-done')));
      await tester.pumpAndSettle();
      await tester.pump();
      expect(controller.filter.selectedBands, ['vhf']);
      expect(controller.filter.hasCustomRange, isFalse);
      expect(controller.filter.hasFrequencyRange, isTrue);
      expect(find.byKey(const ValueKey('filter-count-badge')), findsOneWidget);
      db.close();
    });
  });

  group('WCAG AA contrast for new filter controls', () {
    setUpAll(loadRealFonts);

    for (final spec in AtlasThemeSpec.all) {
      for (final (name, palette) in <(String, AtlasPalette)?>[
        if (spec.dark != null) ('${spec.id}-dark', spec.dark!),
        if (spec.light != null) ('${spec.id}-light', spec.light!),
      ].whereType<(String, AtlasPalette)>()) {
        testWidgets('filter bar text meets WCAG AA: $name', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(412, 900);
          addTearDown(tester.view.reset);
          AppTheme.apply(palette);
          final root = Directory.systemTemp.createTempSync(
            'radio_atlas_fbar_c',
          );
          addTearDown(() {
            if (root.existsSync()) root.deleteSync(recursive: true);
          });
          final db = AppDatabase.memory();
          addTearDown(db.close);
          final controller = AppController(
            await realServices(db, root, states: ['DE']),
          );
          await controller.init();
          // init() applies the saved (default dark) palette; restore the one under test.
          AppTheme.apply(palette);
          controller.updateFilter(
            controller.filter.copyWith(
              repeatersOnly: true,
              serviceType: 'Amateur/Ham',
            ),
          );
          const shot = ValueKey('filter-contrast-shot');
          await tester.pumpWidget(
            RepaintBoundary(
              key: shot,
              child: ChangeNotifierProvider.value(
                value: controller,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.build(palette),
                  home: const Scaffold(body: AtlasFilterBar()),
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
          for (final label in ['Reset', 'Amateur/Ham', 'Repeaters only']) {
            final finder = find.text(label);
            if (finder.evaluate().isEmpty) continue;
            final rect = tester.getRect(finder.first);
            final counts = <int, int>{};
            final pixels = <Color>[];
            for (
              var y = rect.top.ceil() + 1;
              y < rect.bottom.floor() - 1;
              y++
            ) {
              for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
                if (x < 0 || y < 0 || x >= w) continue;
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
            if (pixels.isEmpty) continue;
            final bgValue = counts.entries
                .reduce((a, b) => a.value >= b.value ? a : b)
                .key;
            final bg = Color(bgValue);
            var best = 1.0;
            for (final c in pixels) {
              best = _contrast(c, bg) > best ? _contrast(c, bg) : best;
            }
            expect(best, greaterThanOrEqualTo(4.5), reason: '$label on $name');
          }
        });
      }
    }
  });
}

double _relLum(Color c) {
  double lin(int v) {
    final s = v / 255.0;
    return s <= 0.04045
        ? s / 12.92
        : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * lin((c.r * 255.0).round().clamp(0, 255)) +
      0.7152 * lin((c.g * 255.0).round().clamp(0, 255)) +
      0.0722 * lin((c.b * 255.0).round().clamp(0, 255));
}

double _contrast(Color a, Color b) {
  final l1 = _relLum(a);
  final l2 = _relLum(b);
  final bright = l1 > l2 ? l1 : l2;
  final dark = l1 > l2 ? l2 : l1;
  return (bright + 0.05) / (dark + 0.05);
}
