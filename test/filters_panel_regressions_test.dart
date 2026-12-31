import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/core/rf/receiver_profile.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/features/explore/explore_page.dart';
import 'package:radio_atlas/features/map/map_page.dart';
import 'package:radio_atlas/widgets/filter_bar.dart';

import 'filters_panel_test.dart' as base;

void activateMany(AppController c, {bool map = false}) {
  base.activateSeveralFilters(c);
  final county = c.services.counties.firstWhere((c) => c.stateCode == 'PA');
  c.setRegion(stateCode: 'PA', countyFips: county.countyFips);
  c.updateFilter(
    c.filter.copyWith(
      includeNationwide: false,
      favoritesOnly: true,
      receivableOnly: true,
    ),
  );
  if (map) {
    c.setReceiver(ReceiverProfile.mobile);
    c.setTerrain(TerrainPreset.rural);
  }
}

Rect rectOf(Finder f) {
  final box = f.evaluate().single.renderObject! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

Future<void> goTo(WidgetTester tester, String tab) async {
  await tester.tap(find.text(tab).hitTestable().last);
  await base.settle(tester);
}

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
  });

  group('many active filters', () {
    const cases = <(double, double, double, double)>[
      (320, 640, 1.3, 0),
      (360, 640, 1.3, 0),
      (320, 568, 1.0, 0),
      (320, 568, 1.3, 0),
      (360, 720, 1.0, 300),
      (360, 720, 1.3, 300),
    ];
    for (final (width, height, scale, keyboard) in cases) {
      for (final tab in ['Explore', 'Map']) {
        testWidgets('$tab at ${width.toInt()}x${height.toInt()}, '
            'text $scale, keyboard ${keyboard.toInt()}', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, height);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final c = await base.pumpApp(tester);
          if (tab == 'Map') await goTo(tester, 'Map');
          activateMany(c, map: tab == 'Map');
          await base.settle(tester);
          expect(tester.takeException(), isNull);

          Finder on(Finder f) => find.descendant(
            of: find.byType(tab == 'Map' ? MapPage : ExplorePage),
            matching: f,
          );
          final area = on(find.byKey(const ValueKey('active-filter-chips')));
          expect(area, findsOneWidget);
          final chipFinder = find.descendant(
            of: area,
            matching: find.byWidgetPredicate((w) {
              final key = w.key;
              return w is InkWell &&
                  key is ValueKey<String> &&
                  key.value.startsWith('chip-');
            }),
          );
          final visible = chipFinder.hitTestable();
          expect(visible, findsWidgets);
          final tops = <double>[];
          var chipHeight = 0.0;
          for (var i = 0; i < visible.evaluate().length; i++) {
            final r = rectOf(visible.at(i));
            if (!tops.any((t) => (t - r.top).abs() < 1)) tops.add(r.top);
            if (r.height > chipHeight) chipHeight = r.height;
          }
          expect(tops.length, lessThanOrEqualTo(2));
          expect(
            rectOf(area).height,
            lessThanOrEqualTo(chipHeight * 2 + 6 + 0.01),
          );

          final more = find
              .descendant(of: area, matching: find.textContaining('more'))
              .hitTestable();
          expect(more, findsOneWidget);
          expect(
            rectOf(area).top -
                rectOf(on(find.byKey(const ValueKey('atlas-filter-bar'))))
                    .bottom,
            closeTo(AppTheme.sectionGap, 0.01),
          );
          if (tab == 'Map') {
            expect(
              rectOf(on(find.byKey(const ValueKey('map-viewport')))).top -
                  rectOf(area).bottom,
              closeTo(AppTheme.sectionGap, 0.01),
            );
          } else {
            expect(
              rectOf(on(find.byKey(const ValueKey('explore-count')))).top -
                  rectOf(area).bottom,
              closeTo(AppTheme.sectionGap, 0.01),
            );
          }

          final page = find.byType(tab == 'Map' ? MapPage : ExplorePage);
          final before = rectOf(page);

          // The "+N more" chip opens the sheet with every filter.
          await tester.tap(more);
          await base.settle(tester);
          expect(find.byKey(const ValueKey('filters-sheet')), findsOneWidget);

          if (keyboard > 0) {
            await base.scrollSheetTo(
              tester,
              find.byKey(const ValueKey('filter-min-mhz')),
            );
            await tester.tap(find.byKey(const ValueKey('filter-min-mhz')));
            tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
            await base.settle(tester);
            expect(tester.takeException(), isNull);
            expect(rectOf(page), before);

            final input = find.byKey(const ValueKey('filter-min-mhz'));
            await base.scrollSheetTo(tester, input);
            expect(
              rectOf(input).bottom,
              lessThanOrEqualTo(height - keyboard + 0.01),
            );
            expect(
              rectOf(find.byKey(const ValueKey('filters-done'))).bottom,
              lessThanOrEqualTo(height - keyboard + 0.01),
            );
            tester.view.resetViewInsets();
            await base.settle(tester, 3);
          }

          await tester.tap(find.byKey(const ValueKey('filters-done')));
          await base.settle(tester);
          expect(find.byKey(const ValueKey('filters-sheet')), findsNothing);

          if (keyboard > 0) {
            // The page itself (for example Explore search) also stays put.
            tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
            await base.settle(tester);
            expect(tester.takeException(), isNull);
            expect(rectOf(page), before);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('reset restores nationwide channels', () {
    for (final where in ['bar', 'sheet', 'Map bar', 'Map sheet']) {
      testWidgets(where, (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 720);
        addTearDown(tester.view.reset);
        final c = await base.pumpApp(tester);
        c.updateFilter(c.filter.copyWith(includeNationwide: false));
        await base.settle(tester);

        Finder badge(String tab) => find.descendant(
          of: find.byType(tab == 'Map' ? MapPage : ExplorePage),
          matching: find.byKey(const ValueKey('filter-count-badge')),
        );
        expect(badge('Explore'), findsOneWidget);

        if (where.startsWith('Map')) await goTo(tester, 'Map');

        if (where == 'bar') {
          await tester.tap(
            find.byKey(const ValueKey('filter-reset')).hitTestable(),
          );
        } else if (where == 'Map bar') {
          // Map doesn't show nationwide as its own chip; add another filter so
          // the Map bar's Reset button is available.
          c.updateFilter(c.filter.copyWith(serviceType: 'Marine'));
          await base.settle(tester);
          await tester.tap(
            find.byKey(const ValueKey('filter-reset')).hitTestable(),
          );
        } else {
          await base.openSheet(tester);
          await tester.tap(find.byKey(const ValueKey('filters-reset-all')));
          await base.settle(tester);
          expect(find.text('Filters'), findsWidgets);
          await tester.tap(find.byKey(const ValueKey('filters-done')));
        }
        await base.settle(tester);

        expect(c.filter.includeNationwide, isTrue);
        if (where.startsWith('Map')) await goTo(tester, 'Explore');
        expect(badge('Explore'), findsNothing);
        expect(badge('Map'), findsNothing);
        expect(activeFilterChips(c, showNationwide: true), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('MHz validation', () {
    testWidgets(
      'rejects invalid values, accepts commas, swaps reversed ranges',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(412, 892);
        addTearDown(tester.view.reset);
        final c = await base.pumpApp(tester);
        await base.openSheet(tester);
        final min = find.byKey(const ValueKey('filter-min-mhz'));
        final max = find.byKey(const ValueKey('filter-max-mhz'));
        final error = find.byKey(const ValueKey('filter-frequency-error'));
        await base.scrollSheetTo(tester, max);

        await tester.enterText(min, '144,5');
        // Entering a custom min shows the note that bands are off, which can
        // push Max MHz out of view.
        await tester.ensureVisible(max);
        await tester.pump();
        await tester.enterText(max, '146,25');
        await base.settle(tester, 2);
        expect(c.filter.minHz, 144500000);
        expect(c.filter.maxHz, 146250000);
        expect(error, findsNothing);

        for (final field in [min, max]) {
          for (final invalid in [
            '-1',
            '-0,5',
            'Infinity',
            '-Infinity',
            'NaN',
            '1e309',
            'abc',
            '1,2,3',
          ]) {
            await tester.enterText(field, invalid);
            await tester.pump();
            expect(c.filter.minHz, 144500000, reason: invalid);
            expect(c.filter.maxHz, 146250000, reason: invalid);
            expect(error, findsOneWidget, reason: invalid);
          }
          await tester.enterText(field, field == min ? '144,5' : '146,25');
          await tester.pump();
          expect(error, findsNothing);
        }

        await tester.enterText(min, '300,5');
        await tester.enterText(max, '100');
        await tester.pump();
        expect(c.filter.minHz, 100000000);
        expect(c.filter.maxHz, 300500000);

        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(tester.widget<TextField>(min).controller!.text, '100');
        expect(tester.widget<TextField>(max).controller!.text, '300,5');

        // Done prevents closing while an entry is invalid.
        await tester.enterText(min, '-5');
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('filters-done')));
        await base.settle(tester);
        expect(find.byKey(const ValueKey('filters-sheet')), findsOneWidget);
        expect(error, findsOneWidget);

        await tester.enterText(min, '400');
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('filters-done')));
        await base.settle(tester);
        expect(find.byKey(const ValueKey('filters-sheet')), findsNothing);
        expect(c.filter.minHz, 300500000);
        expect(c.filter.maxHz, 400000000);
        expect(tester.takeException(), isNull);
      },
    );
  });

  testWidgets(
    'Map follows State and County chosen on Explore after reopening',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 892);
      addTearDown(tester.view.reset);
      final c = await base.pumpApp(tester);

      void expectMapInSelectedRegion() {
        final bounds = c.selectedBounds!;
        final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
        final center = map.mapController!.camera.center;
        expect(center.latitude, inInclusiveRange(bounds.minLat, bounds.maxLat));
        expect(
          center.longitude,
          inInclusiveRange(bounds.minLon, bounds.maxLon),
        );
      }

      await goTo(tester, 'Map');
      expect(c.mapCenter, isNotNull);

      await goTo(tester, 'Explore');
      await base.openSheet(tester);
      await tester.tap(find.byKey(const ValueKey('filter-state')));
      await base.settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Pennsylvania');
      await base.settle(tester, 3);
      await tester.tap(find.widgetWithText(ListTile, 'Pennsylvania').last);
      await base.settle(tester);
      await tester.tap(find.byKey(const ValueKey('pick-done')));
      await base.settle(tester);
      await tester.tap(find.byKey(const ValueKey('filters-done')));
      await base.settle(tester);
      expect(c.filter.states, ['PA']);

      await goTo(tester, 'Map');
      expectMapInSelectedRegion();

      await goTo(tester, 'Explore');
      await base.openSheet(tester);
      await tester.tap(find.byKey(const ValueKey('filter-county')));
      await base.settle(tester);
      final county = c.services.counties.firstWhere(
        (county) => county.stateCode == 'PA',
      );
      await tester.enterText(find.byType(TextField).last, county.name);
      await base.settle(tester, 3);
      await tester.tap(find.widgetWithText(ListTile, county.name).last);
      await base.settle(tester);
      await tester.tap(find.byKey(const ValueKey('pick-done')));
      await base.settle(tester);
      await tester.tap(find.byKey(const ValueKey('filters-done')));
      await base.settle(tester);
      expect(c.filter.counties, [county.countyFips]);

      await goTo(tester, 'Map');
      expectMapInSelectedRegion();
      expect(
        tester
            .widget<FlutterMap>(find.byType(FlutterMap))
            .mapController!
            .camera
            .zoom,
        greaterThan(8),
      );

      await goTo(tester, 'Explore');
      c.setRegion();
      await base.settle(tester);
      await goTo(tester, 'Map');
      final cleared = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!
          .camera;
      expect(cleared.center.latitude, closeTo(39.5, 0.01));
      expect(cleared.center.longitude, closeTo(-98.35, 0.01));
      expect(cleared.zoom, closeTo(3.6, 0.01));
      expect(tester.takeException(), isNull);
    },
  );
}
