import 'dart:convert';
import 'dart:io';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/query_filter.dart';
import 'package:radio_atlas/widgets/filter_bar.dart';

import 'filters_panel_test.dart' show openSheet, scrollSheetTo, settle, tapChip;
import 'helpers/test_assets.dart';

late Directory root;

Future<AppController> pumpApp(
  WidgetTester tester, {
  List<String> states = const ['DE', 'PA', 'NJ'],
}) async {
  root = Directory.systemTemp.createTempSync('ra_multi_select');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  final db = AppDatabase.memory();
  addTearDown(db.close);
  final c = AppController(await realServices(db, root, states: states));
  await c.init();
  await tester.pumpWidget(
    ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
  );
  await settle(tester, 3);
  return c;
}

String badgeText(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('filter-count-badge')),
        matching: find.byType(Text),
      ),
    )
    .data!;

Finder chipKeys() => find.byWidgetPredicate((w) {
  final key = w.key;
  return w is InkWell &&
      key is ValueKey<String> &&
      key.value.startsWith('chip-') &&
      !key.value.startsWith('chip-more');
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('combined queries on the catalog', () {
    late AppServicesHolder holder;
    setUp(() async {
      root = Directory.systemTemp.createTempSync('ra_multi_query');
      final db = AppDatabase.memory();
      holder = AppServicesHolder(
        db,
        await realServices(db, root, states: ['DE', 'PA', 'NJ']),
      );
    });
    tearDown(() {
      holder.db.close();
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('(PA OR NJ) AND (Ham OR GMRS) equals the sum of the four pairs', () {
      final db = holder.db;
      const base = FrequencyQuery(includeNationwide: false, limit: 5000);
      int n(FrequencyQuery q) => db.count(q);
      final combined = n(
        base.copyWith(
          stateCodes: ['PA', 'NJ'],
          serviceTypes: ['Amateur/Ham', 'GMRS/FRS'],
        ),
      );
      var pairs = 0;
      for (final s in ['PA', 'NJ']) {
        for (final svc in ['Amateur/Ham', 'GMRS/FRS']) {
          pairs += n(base.copyWith(stateCodes: [s], serviceTypes: [svc]));
        }
      }
      expect(combined, pairs);
      expect(combined, greaterThan(0));
      final rows = db.queryAll(
        base.copyWith(
          stateCodes: ['PA', 'NJ'],
          serviceTypes: ['Amateur/Ham', 'GMRS/FRS'],
        ),
      );
      expect(rows, isNotEmpty);
      expect(
        rows.every((r) => r.stateCode == 'PA' || r.stateCode == 'NJ'),
        isTrue,
      );
      expect(
        rows.every(
          (r) => r.serviceType == 'Amateur/Ham' || r.serviceType == 'GMRS/FRS',
        ),
        isTrue,
      );
      // OR within states: PA OR NJ is PA + NJ.
      expect(
        n(base.copyWith(stateCodes: ['PA', 'NJ'])),
        n(base.copyWith(stateCodes: ['PA'])) +
            n(base.copyWith(stateCodes: ['NJ'])),
      );
    });

    test(
      'several bands combine as OR ranges; custom min/max replaces them',
      () {
        final db = holder.db;
        const base = FrequencyQuery(limit: 5000);
        final hf = db.count(base.copyWith(minHz: 3e6, maxHz: 30e6));
        final uhf = db.count(base.copyWith(minHz: 300e6, maxHz: 512e6));
        final both = db.count(base.copyWith(bands: ['hf', 'uhf']));
        expect(both, hf + uhf);
        expect(both, greaterThan(hf));
        final custom = db.count(
          base.copyWith(bands: ['hf', 'uhf'], minHz: 144e6, maxHz: 148e6),
        );
        expect(custom, db.count(base.copyWith(minHz: 144e6, maxHz: 148e6)));
        expect(custom, isNot(both));
      },
    );

    test('hardware profiles and signal modes combine with OR', () {
      final db = holder.db;
      const base = FrequencyQuery(limit: 5000);
      final marine = db.count(
        base.copyWith(hardwareProfiles: [HardwareProfile.marineVhf]),
      );
      final gmrs = db.count(
        base.copyWith(hardwareProfiles: [HardwareProfile.gmrsFrs]),
      );
      expect(
        db.count(
          base.copyWith(
            hardwareProfiles: [
              HardwareProfile.marineVhf,
              HardwareProfile.gmrsFrs,
            ],
          ),
        ),
        marine + gmrs,
      );
      final dmr = db.count(base.copyWith(signalModes: [SignalModeFilter.dmr]));
      final p25 = db.count(base.copyWith(signalModes: [SignalModeFilter.p25]));
      final orModes = db.count(
        base.copyWith(
          signalModes: [SignalModeFilter.dmr, SignalModeFilter.p25],
        ),
      );
      expect(orModes, greaterThanOrEqualTo(dmr > p25 ? dmr : p25));
      expect(orModes, lessThanOrEqualTo(dmr + p25));
    });

    test('counties narrow only their own state', () {
      final db = holder.db;
      final services = holder.services;
      final paCounty = services.counties.firstWhere((c) => c.stateCode == 'PA');
      const base = FrequencyQuery(includeNationwide: false, limit: 5000);
      final countyPlusNj = db.count(
        base.copyWith(
          stateCodes: ['PA', 'NJ'],
          countyFipsList: [paCounty.countyFips],
        ),
      );
      final countyOnly = db.count(
        base.copyWith(countyFipsList: [paCounty.countyFips]),
      );
      final nj = db.count(base.copyWith(stateCodes: ['NJ']));
      expect(countyPlusNj, countyOnly + nj);
    });

    test(
      'presets built from the current filter respect multi-select',
      () async {
        final c = AppController(holder.services);
        await c.init();
        c.setRegions(stateCodes: ['PA', 'NJ']);
        c.updateFilter(
          c.filter.copyWith(serviceTypes: ['Amateur/Ham', 'GMRS/FRS']),
        );
        final records = c.recordsForPresetSource();
        final expected = holder.db.count(c.filter.copyWith(limit: 5000));
        expect(records.length, expected);
        expect(
          records.every(
            (r) =>
                r.stateCode == 'PA' ||
                r.stateCode == 'NJ' ||
                r.stateCode == 'US',
          ),
          isTrue,
        );
        expect(
          records.every(
            (r) =>
                r.serviceType == 'Amateur/Ham' || r.serviceType == 'GMRS/FRS',
          ),
          isTrue,
        );
      },
    );
  });

  group('controller regions', () {
    test(
      'deselecting a state drops its counties and keeps the others',
      () async {
        root = Directory.systemTemp.createTempSync('ra_multi_region');
        final db = AppDatabase.memory();
        final services = await realServices(
          db,
          root,
          states: ['DE', 'PA', 'NJ'],
        );
        final c = AppController(services);
        await c.init();
        final pa = services.counties.firstWhere((x) => x.stateCode == 'PA');
        final nj = services.counties.firstWhere((x) => x.stateCode == 'NJ');
        c.setRegions(
          stateCodes: ['PA', 'NJ'],
          countyFips: [pa.countyFips, nj.countyFips],
        );
        expect(c.filter.states.toSet(), {'PA', 'NJ'});
        expect(c.filter.counties.toSet(), {pa.countyFips, nj.countyFips});
        c.toggleState('PA');
        expect(c.filter.states, ['NJ']);
        expect(c.filter.counties, [nj.countyFips]);
        db.close();
        root.deleteSync(recursive: true);
      },
    );

    test('union bounds cover every selected region', () async {
      root = Directory.systemTemp.createTempSync('ra_multi_bounds');
      final db = AppDatabase.memory();
      final services = await realServices(db, root, states: ['DE', 'PA', 'NJ']);
      final c = AppController(services);
      await c.init();
      c.setRegions(stateCodes: ['PA']);
      final pa = c.selectedBounds!;
      c.setRegions(stateCodes: ['NJ']);
      final nj = c.selectedBounds!;
      c.setRegions(stateCodes: ['PA', 'NJ']);
      final both = c.selectedBounds!;
      expect(both.minLat, pa.minLat < nj.minLat ? pa.minLat : nj.minLat);
      expect(both.maxLat, pa.maxLat > nj.maxLat ? pa.maxLat : nj.maxLat);
      expect(both.minLon, pa.minLon < nj.minLon ? pa.minLon : nj.minLon);
      expect(both.maxLon, pa.maxLon > nj.maxLon ? pa.maxLon : nj.maxLon);
      db.close();
      root.deleteSync(recursive: true);
    });
  });

  group('persistence', () {
    setUp(() {
      AppController.debugPersistenceInTests = true;
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(() => AppController.debugPersistenceInTests = false);

    test('multi-select sets round trip through the saved view', () async {
      root = Directory.systemTemp.createTempSync('ra_multi_persist');
      final db = AppDatabase.memory();
      final services = await realServices(db, root, states: ['DE', 'PA', 'NJ']);
      final pa = services.counties.firstWhere((x) => x.stateCode == 'PA');
      final nj = services.counties.firstWhere((x) => x.stateCode == 'NJ');
      final c = AppController(services);
      await c.init();
      c.setRegions(
        stateCodes: ['PA', 'NJ'],
        countyFips: [pa.countyFips, nj.countyFips],
      );
      c.updateFilter(
        c.filter.copyWith(
          serviceTypes: ['Amateur/Ham', 'GMRS/FRS'],
          hardwareProfiles: [
            HardwareProfile.marineVhf,
            HardwareProfile.gmrsFrs,
          ],
          signalModes: [SignalModeFilter.dmr, SignalModeFilter.p25],
          bands: ['vhf', 'uhf'],
        ),
      );
      await c.saveLastView();
      final prefs = await SharedPreferences.getInstance();
      final saved =
          jsonDecode(prefs.getString(AppController.lastViewKey)!) as Map;
      expect(saved['schemaVersion'], 2);
      final filter = (saved['filter'] as Map).cast<String, Object?>();
      expect((filter['stateCodes'] as List).toSet(), {'PA', 'NJ'});
      expect((filter['countyFips'] as List).length, 2);
      expect((filter['serviceTypes'] as List).toSet(), {
        'Amateur/Ham',
        'GMRS/FRS',
      });
      expect((filter['bands'] as List).toSet(), {'vhf', 'uhf'});

      final again = AppController(services);
      await again.init();
      expect(again.filter.states.toSet(), {'PA', 'NJ'});
      expect(again.filter.counties.toSet(), {pa.countyFips, nj.countyFips});
      expect(again.filter.services.toSet(), {'Amateur/Ham', 'GMRS/FRS'});
      expect(again.filter.hardware.toSet(), {
        HardwareProfile.marineVhf,
        HardwareProfile.gmrsFrs,
      });
      expect(again.filter.signals.toSet(), {
        SignalModeFilter.dmr,
        SignalModeFilter.p25,
      });
      expect(again.filter.selectedBands.toSet(), {'vhf', 'uhf'});
      db.close();
      root.deleteSync(recursive: true);
    });

    test(
      'version 1 single-value payload migrates into one-item lists',
      () async {
        root = Directory.systemTemp.createTempSync('ra_multi_v1');
        final db = AppDatabase.memory();
        final services = await realServices(db, root, states: ['DE', 'PA']);
        SharedPreferences.setMockInitialValues({
          AppController.lastViewKey: jsonEncode({
            'schemaVersion': 1,
            'tab': 'explore',
            'stateCode': 'PA',
            'serviceType': 'Marine',
            'hardwareProfile': 'gmrsFrs',
            'signalMode': 'dmr',
          }),
        });
        final c = AppController(services);
        await c.init();
        expect(c.filter.states, ['PA']);
        expect(c.filter.services, ['Marine']);
        expect(c.filter.hardware, [HardwareProfile.gmrsFrs]);
        expect(c.filter.signals, [SignalModeFilter.dmr]);
        db.close();
        root.deleteSync(recursive: true);
      },
    );
  });

  testWidgets('one chip per value, badge equals chip count, chip removes one', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 900);
    addTearDown(tester.view.reset);
    final c = await pumpApp(tester);
    c.setRegions(stateCodes: ['PA', 'NJ']);
    c.updateFilter(
      c.filter.copyWith(
        serviceTypes: ['Amateur/Ham', 'GMRS/FRS'],
        bands: ['vhf', 'uhf'],
        hardwareProfiles: [HardwareProfile.marineVhf],
        signalModes: [SignalModeFilter.dmr, SignalModeFilter.p25],
      ),
    );
    await settle(tester, 3);
    // 2 states + 2 services + 2 bands + 1 hardware + 2 modes = 9.
    expect(activeFilterChips(c).length, 9);
    expect(badgeText(tester), '9');
    expect(find.byKey(const ValueKey('chip-state-PA')), findsOneWidget);
    expect(find.byKey(const ValueKey('chip-state-NJ')), findsOneWidget);
    expect(find.byKey(const ValueKey('chip-band-vhf')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chip-state-NJ')));
    await settle(tester, 3);
    expect(c.filter.states, ['PA']);
    expect(c.filter.services.toSet(), {'Amateur/Ham', 'GMRS/FRS'});
    expect(badgeText(tester), '8');
    expect(activeFilterChips(c).length, 8);
  });

  testWidgets('sheet toggles several values and county follows its state', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 1200);
    addTearDown(tester.view.reset);
    final c = await pumpApp(tester);
    await openSheet(tester);

    await scrollSheetTo(tester, find.byKey(const ValueKey('filter-state')));
    await tester.tap(find.byKey(const ValueKey('filter-state')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey('pick-search')),
      'pennsylv',
    );
    await settle(tester, 3);
    await tester.tap(find.widgetWithText(ListTile, 'Pennsylvania').last);
    await tester.enterText(find.byKey(const ValueKey('pick-search')), '');
    await settle(tester, 3);
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('pick-search')), 'jersey');
    await settle(tester, 3);
    await tester.tap(find.byKey(const ValueKey('pick-NJ')));
    await settle(tester);
    expect(c.filter.states.toSet(), {'PA', 'NJ'});
    await tester.tap(find.byKey(const ValueKey('pick-done')));
    await settle(tester);

    await tapChip(tester, 'filter-service-Amateur/Ham');
    await tapChip(tester, 'filter-service-GMRS/FRS');
    expect(c.filter.services.toSet(), {'Amateur/Ham', 'GMRS/FRS'});
    await tapChip(tester, 'band-vhf');
    await tapChip(tester, 'band-uhf');
    expect(c.filter.selectedBands.toSet(), {'vhf', 'uhf'});

    // Custom range replaces the bands and disables them.
    await scrollSheetTo(tester, find.byKey(const ValueKey('filter-min-mhz')));
    await tester.enterText(find.byKey(const ValueKey('filter-min-mhz')), '150');
    await settle(tester);
    expect(c.filter.hasCustomRange, isTrue);
    await scrollSheetTo(tester, find.byKey(const ValueKey('band-vhf')));
    expect(find.byKey(const ValueKey('bands-custom-note')), findsOneWidget);
    expect(
      tester
          .widget<FilterChip>(find.byKey(const ValueKey('band-vhf')))
          .onSelected,
      isNull,
    );

    // County list groups by the selected states; deselecting PA drops its county.
    final pa = c.services.counties.firstWhere((x) => x.stateCode == 'PA');
    c.toggleCounty(pa.countyFips);
    await settle(tester);
    c.toggleState('PA');
    await settle(tester);
    expect(c.filter.states, ['NJ']);
    expect(c.filter.counties, isEmpty);

    await tester.tap(find.byKey(const ValueKey('filters-reset-all')));
    await settle(tester);
    expect(c.filter.states, isEmpty);
    expect(c.filter.counties, isEmpty);
    expect(c.filter.services, isEmpty);
    expect(c.filter.selectedBands, isEmpty);
    expect(c.filter.hasCustomRange, isFalse);
    expect(activeFilterChips(c), isEmpty);
  });

  testWidgets('Reset all clears every multi-select group', (tester) async {
    final c = await pumpApp(tester);
    c.setRegions(stateCodes: ['PA', 'NJ']);
    c.updateFilter(
      c.filter.copyWith(
        serviceTypes: ['Amateur/Ham', 'Marine'],
        bands: ['hf', 'vhf'],
        hardwareProfiles: [HardwareProfile.marineVhf, HardwareProfile.gmrsFrs],
        signalModes: [SignalModeFilter.fm, SignalModeFilter.am],
        favoritesOnly: true,
      ),
    );
    await settle(tester, 2);
    resetAllFilters(c);
    await settle(tester, 2);
    expect(c.filter.states, isEmpty);
    expect(c.filter.services, isEmpty);
    expect(c.filter.selectedBands, isEmpty);
    expect(c.filter.hardware, isEmpty);
    expect(c.filter.signals, isEmpty);
    expect(c.filter.favoritesOnly, isFalse);
    expect(activeFilterChips(c), isEmpty);
  });

  testWidgets('Map fits several states with a single camera move', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 900);
    addTearDown(tester.view.reset);
    final c = await pumpApp(tester);
    await tester.tap(find.text('Map').hitTestable());
    await settle(tester, 6);
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final events = <MapEvent>[];
    final sub = map.mapController!.mapEventStream.listen(events.add);
    addTearDown(sub.cancel);

    c.setRegions(stateCodes: ['PA', 'NJ']);
    await settle(tester, 6);
    final moves = events
        .where(
          (e) =>
              e is MapEventMove ||
              e is MapEventMoveEnd ||
              e is MapEventFlingAnimation,
        )
        .where((e) => e is! MapEventMoveEnd)
        .length;
    expect(moves, 1, reason: 'events: $events');
    final bounds = c.selectedBounds!;
    final camera = map.mapController!.camera;
    final visible = camera.visibleBounds;
    expect(visible.south, lessThanOrEqualTo(bounds.minLat + 0.01));
    expect(visible.north, greaterThanOrEqualTo(bounds.maxLat - 0.01));
    expect(visible.west, lessThanOrEqualTo(bounds.minLon + 0.01));
    expect(visible.east, greaterThanOrEqualTo(bounds.maxLon - 0.01));
  });

  for (final width in [320.0, 360.0]) {
    for (final tab in ['Explore', 'Map']) {
      testWidgets(
        '$tab multi-select at ${width.toInt()}px, text 1.3: no overflow',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 700);
          tester.platformDispatcher.textScaleFactorTestValue = 1.3;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final c = await pumpApp(tester);
          if (tab == 'Map') {
            await tester.tap(find.text('Map').hitTestable());
            await settle(tester, 4);
          }
          final pa = c.services.counties
              .where((x) => x.stateCode == 'PA')
              .take(2);
          final nj = c.services.counties.firstWhere((x) => x.stateCode == 'NJ');
          c.setRegions(
            stateCodes: ['PA', 'NJ', 'DE'],
            countyFips: [...pa.map((x) => x.countyFips), nj.countyFips],
          );
          c.updateFilter(
            c.filter
                .copyWith(
                  serviceTypes: ['Amateur/Ham', 'GMRS/FRS', 'Marine'],
                  bands: ['hf', 'vhf', 'uhf'],
                  hardwareProfiles: [
                    HardwareProfile.analogFmHandheld,
                    HardwareProfile.digitalP25Scanner,
                  ],
                  signalModes: [SignalModeFilter.dmr, SignalModeFilter.p25],
                  favoritesOnly: true,
                )
                .withRepeaterFilter(RepeaterFilter.repeatersOnly),
          );
          await settle(tester, 4);
          expect(tester.takeException(), isNull);
          expect(
            badgeText(tester),
            '${activeFilterChips(c, showNationwide: tab == 'Map', showMapControls: tab == 'Map').length}',
          );

          final area = find.byKey(const ValueKey('active-filter-chips'));
          expect(area, findsOneWidget);
          final tops = <double>[];
          for (final e in chipKeys().hitTestable().evaluate()) {
            final box = e.renderObject! as RenderBox;
            final top = box.localToGlobal(Offset.zero).dy;
            if (!tops.any((t) => (t - top).abs() < 1)) tops.add(top);
          }
          expect(tops.length, lessThanOrEqualTo(2));
          expect(find.textContaining('more'), findsWidgets);

          await openSheet(tester);
          expect(tester.takeException(), isNull);
          for (final key in [
            'filter-service',
            'filter-bands',
            'filter-hardware',
            'filter-signal-mode',
          ]) {
            await scrollSheetTo(tester, find.byKey(ValueKey(key)));
            expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
            expect(tester.takeException(), isNull, reason: key);
          }
          await scrollSheetTo(
            tester,
            find.byKey(const ValueKey('filter-state')),
          );
          await tester.tap(find.byKey(const ValueKey('filter-state')));
          await settle(tester);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const ValueKey('pick-done')));
          await settle(tester);
          await tester.tap(find.byKey(const ValueKey('filter-county')));
          await settle(tester);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

class AppServicesHolder {
  AppServicesHolder(this.db, this.services);
  final AppDatabase db;
  final dynamic services;
}
