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
import 'package:radio_atlas/core/rf/receiver_profile.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/query_filter.dart';
import 'package:radio_atlas/features/explore/explore_page.dart';
import 'package:radio_atlas/features/map/map_page.dart';
import 'package:radio_atlas/widgets/filter_bar.dart';
import 'package:radio_atlas/widgets/frequency_tile.dart';

import 'helpers/test_assets.dart';
import 'ui_polish_test.dart' show loadRealFonts;

/// Set FILTERS_PANEL_SHOTS=/path to also write screenshot PNGs.
final String? shotsDir = Platform.environment['FILTERS_PANEL_SHOTS'];

Future<void> settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder filtersButton() =>
    find.byKey(const ValueKey('filters-button')).hitTestable();

Future<AppController> pumpApp(
  WidgetTester tester, {
  List<String> states = const ['DE', 'PA'],
}) async {
  final root = Directory.systemTemp.createTempSync('ra_filters_panel');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  final db = AppDatabase.memory();
  addTearDown(db.close);
  final controller = AppController(
    await realServices(db, root, states: states),
  );
  await controller.init();
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('filters-panel-shot'),
      child: ChangeNotifierProvider.value(
        value: controller,
        child: const RadioAtlasApp(),
      ),
    ),
  );
  await settle(tester, 3);
  return controller;
}

Future<void> openSheet(WidgetTester tester) async {
  await tester.tap(filtersButton());
  await settle(tester);
  expect(find.byKey(const ValueKey('filters-sheet')), findsOneWidget);
}

Future<void> scrollSheetTo(WidgetTester tester, Finder target) async {
  // Drive the sheet list through its ScrollPosition: drags can dismiss the
  // draggable sheet, and lazily built rows above the viewport are not in the tree.
  final scrollable = find
      .descendant(
        of: find.byKey(const ValueKey('filters-sheet-list')),
        matching: find.byType(Scrollable),
      )
      .evaluate()
      .first;
  final position = (scrollable as StatefulElement).state as ScrollableState;
  final p = position.position;
  Future<void> jump(double offset) async {
    p.jumpTo(offset.clamp(p.minScrollExtent, p.maxScrollExtent));
    await settle(tester, 2);
  }

  await jump(0);
  for (var i = 0; i < 40 && target.hitTestable().evaluate().isEmpty; i++) {
    if (p.pixels >= p.maxScrollExtent) break;
    await jump(p.pixels + 120);
  }
  if (target.evaluate().isNotEmpty) {
    await tester.ensureVisible(target.first);
    await settle(tester, 3);
  }
}

Future<void> pickDropdown(WidgetTester tester, String key, String label) async {
  final target = find.byKey(ValueKey(key));
  await scrollSheetTo(tester, target);
  await tester.tap(target);
  await settle(tester);
  await tester.tap(find.text(label).last);
  await settle(tester);
}

/// Scrolls a multi-select chip (or a group's Clear) into view and taps it.
Future<void> tapChip(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await scrollSheetTo(tester, target);
  await tester.tap(target);
  await settle(tester);
}

/// No scrollable on screen may scroll horizontally.
void expectNoHorizontalScrollables(WidgetTester tester) {
  for (final e in find.byType(Scrollable).evaluate()) {
    final s = e.widget as Scrollable;
    // Text fields scroll their own text horizontally; that is not a control row.
    if (e.findAncestorWidgetOfExactType<EditableText>() != null) continue;
    expect(
      axisDirectionToAxis(s.axisDirection),
      Axis.vertical,
      reason: 'horizontal scrollable found: $s',
    );
  }
}

Future<void> saveShot(WidgetTester tester, String name) async {
  if (shotsDir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('filters-panel-shot')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(shotsDir!).createSync(recursive: true);
    File('$shotsDir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void activateSeveralFilters(AppController c) {
  c.setRegion(stateCode: 'PA');
  c.updateFilter(
    c.filter
        .copyWith(
          serviceType: 'Amateur/Ham',
          hardwareProfile: HardwareProfile.analogFmHandheld,
          signalMode: SignalModeFilter.fm,
          minHz: FrequencyBandPreset.vhf.minHz,
          maxHz: FrequencyBandPreset.vhf.maxHz,
        )
        .withRepeaterFilter(RepeaterFilter.repeatersWithTone),
  );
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

  group('Filters bar layout', () {
    for (final width in [320.0, 360.0]) {
      for (final tab in ['Explore', 'Map']) {
        testWidgets(
          '$tab at ${width.toInt()}px: no overflow, no sideways scroll',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = Size(width, 720);
            addTearDown(tester.view.reset);
            // Fresh controller for every width/tab combination.
            final controller = await pumpApp(tester);
            if (tab == 'Map') {
              await tester.tap(find.text('Map').hitTestable());
              await settle(tester);
            }
            expect(filtersButton(), findsOneWidget);
            expect(find.text('All states'), findsNothing);
            expect(find.byTooltip('Radio presets'), findsNothing);
            expect(tester.takeException(), isNull);
            expectNoHorizontalScrollables(tester);

            activateSeveralFilters(controller);
            if (tab == 'Map') {
              controller.setReceiver(ReceiverProfile.mobile);
              controller.setTerrain(TerrainPreset.rural);
            }
            await settle(tester);
            expect(
              find.byKey(const ValueKey('filter-count-badge')).hitTestable(),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('filter-reset')).hitTestable(),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('active-filter-chips')),
              findsOneWidget,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '$tab $width with filters',
            );
            expectNoHorizontalScrollables(tester);

            // Large text must not overflow either.
            tester.platformDispatcher.textScaleFactorTestValue = 1.3;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            await settle(tester, 3);
            expect(
              tester.takeException(),
              isNull,
              reason: '$tab $width large text',
            );

            await openSheet(tester);
            expect(tester.takeException(), isNull, reason: '$tab $width sheet');
            expectNoHorizontalScrollables(tester);
          },
        );
      }
    }
  });

  group('Filters bar spacing and alignment', () {
    for (final width in [320.0, 360.0, 412.0]) {
      testWidgets('Explore and Map spacing and edges at ${width.toInt()}px', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 892);
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final controller = await pumpApp(tester);

        for (final tab in ['Explore', 'Map']) {
          if (tab == 'Map') {
            await tester.tap(find.text('Map').hitTestable());
            await settle(tester);
          }
          Finder on(Finder f) => find.descendant(
            of: find.byType(tab == 'Map' ? MapPage : ExplorePage),
            matching: f,
          );
          Rect rect(Finder f) {
            final box = f.evaluate().single.renderObject! as RenderBox;
            return box.localToGlobal(Offset.zero) & box.size;
          }

          Rect key(String k) => rect(on(find.byKey(ValueKey(k))));

          void sameEdges(Rect a, Rect b, String reason) {
            expect(a.left, closeTo(b.left, 0.01), reason: '$reason left');
            expect(a.right, closeTo(b.right, 0.01), reason: '$reason right');
          }

          for (final scale in [1.0, 1.3]) {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            for (final active in [false, true]) {
              resetAllFilters(controller, includeMapControls: true);
              if (active) {
                activateSeveralFilters(controller);
                if (tab == 'Map') {
                  controller.setReceiver(ReceiverProfile.mobile);
                  controller.setTerrain(TerrainPreset.rural);
                }
              }
              await settle(tester, 4);
              final why =
                  '$tab ${width.toInt()}px, scale $scale, active $active';
              expect(tester.takeException(), isNull, reason: why);

              final bar = key('atlas-filter-bar');
              expect(bar.left, closeTo(AppTheme.pageInset, 0.01), reason: why);
              expect(
                bar.right,
                closeTo(width - AppTheme.pageInset, 0.01),
                reason: why,
              );

              Rect bottomContent = bar;
              if (active) {
                expect(
                  on(find.byKey(const ValueKey('filter-count-badge'))),
                  findsOneWidget,
                );
                expect(
                  on(find.byKey(const ValueKey('filter-reset'))),
                  findsOneWidget,
                );
                final chips = key('active-filter-chips');
                sameEdges(bar, chips, '$why chips');
                expect(
                  key('chip-state').left,
                  closeTo(bar.left, 0.01),
                  reason: why,
                );
                expect(
                  chips.top - bar.bottom,
                  closeTo(AppTheme.sectionGap, 0.01),
                  reason: '$why bar to chips',
                );
                bottomContent = chips;
              } else {
                expect(
                  on(find.byKey(const ValueKey('active-filter-chips'))),
                  findsNothing,
                );
              }

              if (tab == 'Explore') {
                final header = key('explore-header');
                final search = key('explore-search');
                final count = key('explore-count');
                sameEdges(search, bar, '$why search and bar');
                sameEdges(search, count, '$why search and count');
                final tiles = on(find.byType(FrequencyTile));
                expect(tiles, findsWidgets, reason: '$why no channel cards');
                final card = rect(
                  find
                      .descendant(
                        of: tiles.first,
                        matching: find.byType(Material),
                      )
                      .first,
                );
                sameEdges(search, card, '$why search and first card');
                final headerToSearch = search.top - header.bottom;
                final searchToBar = bar.top - search.bottom;
                final barToBelow = active
                    ? key('active-filter-chips').top - bar.bottom
                    : count.top - bar.bottom;
                expect(headerToSearch, closeTo(12, 0.01), reason: why);
                expect(
                  searchToBar,
                  closeTo(headerToSearch, 0.01),
                  reason: '$why search to bar',
                );
                expect(
                  barToBelow,
                  closeTo(headerToSearch, 0.01),
                  reason: '$why bar to content below',
                );
                expect(
                  count.top - bottomContent.bottom,
                  closeTo(headerToSearch, 0.01),
                  reason: '$why content to count',
                );
              } else {
                final header = rect(on(find.byType(AppBar)));
                final mapFinder = on(
                  find.byKey(const ValueKey('map-viewport')),
                );
                final map = rect(mapFinder);
                final above = bar.top - header.bottom;
                final below = map.top - bottomContent.bottom;
                expect(above, closeTo(12, 0.01), reason: why);
                expect(below, closeTo(above, 0.01), reason: why);
                if (!active) {
                  expect(
                    map.top - bar.bottom,
                    closeTo(above, 0.01),
                    reason: why,
                  );
                }
                expect(
                  tester.widget<ClipRect>(mapFinder).clipBehavior,
                  isNot(Clip.none),
                );
              }

              // Inner content is vertically centered.
              final button = on(find.byKey(const ValueKey('filters-button')));
              final content = rect(
                find.descendant(of: button, matching: find.byType(Row)).first,
              );
              expect(
                content.top - bar.top,
                closeTo(bar.bottom - content.bottom, 0.01),
                reason: '$why inner vertical padding',
              );
              expect(
                content.top - bar.top,
                greaterThanOrEqualTo(AppTheme.filterBarPaddingV - 0.01),
                reason: why,
              );
              expect(
                content.left - bar.left,
                closeTo(AppTheme.filterBarPaddingH, 0.01),
                reason: why,
              );

              final label = rect(
                find.descendant(of: button, matching: find.text('Filters')),
              );
              final summaryFinder = on(
                find.byKey(const ValueKey('filters-summary')),
              );
              final summary = rect(summaryFinder);
              final chevron = rect(
                find.descendant(
                  of: button,
                  matching: find.byIcon(Icons.expand_more_rounded),
                ),
              );
              expect(label.center.dy, closeTo(bar.center.dy, 0.5), reason: why);
              expect(
                summary.center.dy,
                closeTo(bar.center.dy, 0.5),
                reason: why,
              );
              expect(summary.left, greaterThanOrEqualTo(label.right));
              expect(tester.widget<Text>(summaryFinder).maxLines, 1);
              expect(
                tester.widget<Text>(summaryFinder).overflow,
                TextOverflow.ellipsis,
              );

              if (active) {
                final badge = key('filter-count-badge');
                final resetText = rect(
                  find.descendant(
                    of: on(find.byKey(const ValueKey('filter-reset'))),
                    matching: find.text('Reset'),
                  ),
                );
                expect(
                  badge.left - chevron.right,
                  closeTo(8, 0.01),
                  reason: why,
                );
                expect(
                  badge.center.dy,
                  closeTo(bar.center.dy, 0.5),
                  reason: why,
                );
                expect(
                  resetText.center.dy,
                  closeTo(bar.center.dy, 0.5),
                  reason: why,
                );
                expect(
                  bar.right - resetText.right,
                  closeTo(AppTheme.filterBarPaddingH, 0.5),
                  reason: '$why Reset right padding',
                );
              } else {
                expect(
                  bar.right - chevron.right,
                  closeTo(AppTheme.filterBarPaddingH, 0.01),
                  reason: '$why summary at right edge',
                );
              }
            }
          }
          resetAllFilters(controller, includeMapControls: true);
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          await settle(tester, 3);
        }
      });
    }
  });

  group('Explore card spacing and Map selected channel', () {
    for (final width in [320.0, 360.0, 412.0]) {
      testWidgets(
        'card gaps and selected channel edges at ${width.toInt()}px',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 892);
          addTearDown(tester.view.reset);
          final controller = await pumpApp(tester);

          Rect rect(Finder f) {
            final box = f.evaluate().single.renderObject! as RenderBox;
            return box.localToGlobal(Offset.zero) & box.size;
          }

          Finder on(Type page, Finder f) =>
              find.descendant(of: find.byType(page), matching: f);
          Rect exploreKey(String k) =>
              rect(on(ExplorePage, find.byKey(ValueKey(k))));
          Rect cardAt(int i) => rect(
            find
                .descendant(
                  of: on(ExplorePage, find.byType(FrequencyTile)).at(i),
                  matching: find.byType(Material),
                )
                .first,
          );

          for (final active in [false, true]) {
            resetAllFilters(controller, includeMapControls: true);
            if (active) activateSeveralFilters(controller);
            await settle(tester, 4);
            final why = '${width.toInt()}px, active $active';
            final first = cardAt(0);
            final second = cardAt(1);
            final count = exploreKey('explore-count');

            expect(
              first.top - count.bottom,
              closeTo(12, 0.01),
              reason: '$why count to first card',
            );
            if (active) {
              final chips = exploreKey('active-filter-chips');
              expect(
                count.top - chips.bottom,
                closeTo(12, 0.01),
                reason: '$why chips to count',
              );
              expect(
                first.top - chips.bottom,
                closeTo(12 + count.height + 12, 0.01),
                reason: '$why chips to first card',
              );
            }
            // Each card still has 5px below and above: 10px between cards.
            expect(
              second.top - first.bottom,
              closeTo(10, 0.01),
              reason: '$why between cards',
            );
            expect(tester.takeException(), isNull, reason: why);
          }

          resetAllFilters(controller, includeMapControls: true);
          final record = controller.page.first;
          await tester.tap(find.text('Map').hitTestable());
          await settle(tester);
          controller.select(record);
          await settle(tester);

          final selected = rect(
            find.byKey(const ValueKey('map-selected-channel-content')),
          );
          final bar = rect(
            on(MapPage, find.byKey(const ValueKey('atlas-filter-bar'))),
          );
          expect(selected.left, closeTo(bar.left, 0.01));
          expect(selected.right, closeTo(bar.right, 0.01));
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('Filters sheet', () {
    testWidgets('open, change filters live, Reset all, Done', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.reset);
      final controller = await pumpApp(tester);
      expect(find.byKey(const ValueKey('filter-count-badge')), findsNothing);

      await openSheet(tester);
      for (final key in [
        'filter-state',
        'filter-county',
        'filter-service',
        'filter-repeaters-menu',
        'band-vhf',
        'filter-min-mhz',
        'filter-max-mhz',
        'filter-hardware',
        'filter-signal-mode',
      ]) {
        final f = find.byKey(ValueKey(key));
        await scrollSheetTo(tester, f);
        expect(f, findsOneWidget, reason: key);
      }
      // Map-only controls are not shown on Explore.
      expect(find.byKey(const ValueKey('map-receiver')), findsNothing);

      await tapChip(tester, 'filter-service-Amateur/Ham');
      expect(controller.filter.services, ['Amateur/Ham']);
      await pickDropdown(
        tester,
        'filter-repeaters-menu',
        'Repeaters with PL tone',
      );
      expect(controller.filter.toneOnly, isTrue);
      await scrollSheetTo(tester, find.byKey(const ValueKey('band-uhf')));
      await tester.tap(find.byKey(const ValueKey('band-uhf')));
      await settle(tester);
      expect(controller.filter.selectedBands, ['uhf']);
      expect(controller.filter.minHz, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('filter-min-mhz')),
        '144',
      );
      await settle(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('filter-max-mhz')));
      await settle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('filter-max-mhz')),
        '148',
      );
      await settle(tester);
      expect(controller.filter.minHz, 144e6);
      expect(controller.filter.maxHz, 148e6);
      await tapChip(tester, 'filter-hardware-marineVhf');
      expect(controller.filter.hardware, [HardwareProfile.marineVhf]);
      await tapChip(tester, 'filter-hardware-clear');
      expect(controller.filter.hardware, isEmpty);
      await tapChip(tester, 'filter-signal-mode-dmr');
      expect(controller.filter.signals, [SignalModeFilter.dmr]);
      await tapChip(tester, 'filter-signal-mode-clear');
      expect(controller.filter.signals, isEmpty);
      await tapChip(tester, 'filter-service-clear');
      expect(controller.filter.services, isEmpty);

      // State + county through the searchable pickers.
      await scrollSheetTo(tester, find.byKey(const ValueKey('filter-state')));
      await tester.tap(find.byKey(const ValueKey('filter-state')));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'pennsylv');
      await settle(tester, 3);
      await tester.tap(find.widgetWithText(ListTile, 'Pennsylvania').last);
      await settle(tester);
      expect(controller.filter.states, ['PA']);
      await tester.tap(find.byKey(const ValueKey('pick-done')));
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey('filters-reset-all')));
      await settle(tester);
      expect(controller.filter.states, isEmpty);
      expect(controller.filter.counties, isEmpty);
      expect(controller.filter.repeatersOnly, isFalse);
      expect(controller.filter.hasFrequencyRange, isFalse);
      expect(controller.filter.services, isEmpty);

      await tester.tap(find.byKey(const ValueKey('filters-done')));
      await settle(tester);
      expect(find.byKey(const ValueKey('filters-sheet')), findsNothing);
    });

    testWidgets('badge counts active filters and chips remove them', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 900);
      addTearDown(tester.view.reset);
      final controller = await pumpApp(tester);
      String badge() => tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('filter-count-badge')),
              matching: find.byType(Text),
            ),
          )
          .data!;

      controller.updateFilter(
        controller.filter.copyWith(serviceType: 'Marine'),
      );
      await settle(tester, 2);
      expect(badge(), '1');
      controller.updateFilter(
        controller.filter.withRepeaterFilter(RepeaterFilter.repeatersOnly),
      );
      await settle(tester, 2);
      expect(badge(), '2');
      controller.setRegion(stateCode: 'DE');
      await settle(tester, 2);
      expect(badge(), '3');

      await tester.tap(find.byKey(const ValueKey('chip-service')));
      await settle(tester, 2);
      expect(controller.filter.services, isEmpty);
      expect(badge(), '2');
      await tester.tap(find.byKey(const ValueKey('chip-state')));
      await settle(tester, 2);
      expect(controller.filter.states, isEmpty);

      await tester.tap(find.byKey(const ValueKey('filter-reset')));
      await settle(tester, 2);
      expect(controller.filter.repeatersOnly, isFalse);
      expect(find.byKey(const ValueKey('filter-count-badge')), findsNothing);
    });

    testWidgets('filters chosen on Explore carry over to Map', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 900);
      addTearDown(tester.view.reset);
      final controller = await pumpApp(tester);
      await openSheet(tester);
      await tapChip(tester, 'filter-service-Marine');
      await tester.tap(find.byKey(const ValueKey('filters-done')));
      await settle(tester);
      await tester.tap(find.text('Map').hitTestable());
      await settle(tester);
      expect(controller.filter.services, ['Marine']);
      expect(
        find.byKey(const ValueKey('chip-service')).hitTestable(),
        findsOneWidget,
      );
    });

    testWidgets('Map Receiver and Terrain in the sheet update the controller', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.reset);
      final controller = await pumpApp(tester);
      await tester.tap(find.text('Map').hitTestable());
      await settle(tester);
      expect(find.byKey(const ValueKey('map-receiver')), findsNothing);
      expect(controller.receiver.kind, ReceiverProfile.handheld.kind);
      expect(controller.terrain, TerrainPreset.suburban);

      await openSheet(tester);
      await pickDropdown(tester, 'map-receiver', 'Mobile whip');
      expect(controller.receiver.kind, ReceiverKind.mobileWhip);
      await pickDropdown(tester, 'map-terrain', 'Rural');
      expect(controller.terrain, TerrainPreset.rural);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('filters-reset-all')));
      await settle(tester);
      expect(controller.receiver.kind, ReceiverProfile.handheld.kind);
      expect(controller.terrain, TerrainPreset.suburban);
      await tester.tap(find.byKey(const ValueKey('filters-done')));
      await settle(tester);
      expect(find.byKey(const ValueKey('filters-sheet')), findsNothing);
    });

    testWidgets('MHz inputs stay visible above the keyboard', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.reset);
      await pumpApp(tester);
      await openSheet(tester);
      await scrollSheetTo(tester, find.byKey(const ValueKey('filter-min-mhz')));
      await tester.showKeyboard(find.byKey(const ValueKey('filter-min-mhz')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await settle(tester, 4);
      final rect = tester.getRect(find.byKey(const ValueKey('filter-min-mhz')));
      expect(rect.bottom, lessThanOrEqualTo(720 - 300));
      expect(
        tester.getRect(find.byKey(const ValueKey('filters-done'))).bottom,
        lessThanOrEqualTo(420),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('screenshots', () {
    setUpAll(loadRealFonts);
    testWidgets('capture Explore, Map and Filters sheets', (tester) async {
      tester.view.physicalSize = const Size(412, 892) * 2.5;
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      final controller = await pumpApp(tester);
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/logo/radio_atlas_logo.png'),
          tester.element(find.byType(RadioAtlasApp)),
        ),
      );
      await settle(tester, 3);
      await saveShot(tester, 'explore');
      activateSeveralFilters(controller);
      await settle(tester);
      await saveShot(tester, 'explore-active-filters');
      await openSheet(tester);
      await saveShot(tester, 'filters-sheet');
      await tester.tap(find.byKey(const ValueKey('filters-done')));
      await settle(tester);
      await tester.tap(find.text('Map').hitTestable());
      await settle(tester);
      controller.setReceiver(ReceiverProfile.mobile);
      await settle(tester);
      await saveShot(tester, 'map');
      await openSheet(tester);
      await scrollSheetTo(tester, find.byKey(const ValueKey('map-terrain')));
      await saveShot(tester, 'filters-sheet-map');
      expect(tester.takeException(), isNull);
    });
    testWidgets('capture many filters with capped chip area', (tester) async {
      tester.view.physicalSize = const Size(360, 740) * 2.5;
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      final controller = await pumpApp(tester);
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/logo/radio_atlas_logo.png'),
          tester.element(find.byType(RadioAtlasApp)),
        ),
      );
      activateSeveralFilters(controller);
      final county = controller.services.counties.firstWhere(
        (c) => c.stateCode == 'PA',
      );
      controller.setRegion(stateCode: 'PA', countyFips: county.countyFips);
      controller.updateFilter(
        controller.filter.copyWith(includeNationwide: false),
      );
      await settle(tester);
      await saveShot(tester, 'explore-many-filters');
      await tester.tap(find.text('Map').hitTestable());
      await settle(tester);
      controller.setReceiver(ReceiverProfile.mobile);
      controller.setTerrain(TerrainPreset.rural);
      await settle(tester);
      await saveShot(tester, 'map-many-filters');
      expect(tester.takeException(), isNull);
    });
    for (final width in [320.0, 412.0]) {
      testWidgets('capture Explore at ${width.toInt()}px', (tester) async {
        tester.view.physicalSize = Size(width, width == 320 ? 720 : 892) * 2.5;
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.reset);
        await pumpApp(tester);
        await tester.runAsync(
          () => precacheImage(
            const AssetImage('assets/logo/radio_atlas_logo.png'),
            tester.element(find.byType(RadioAtlasApp)),
          ),
        );
        await settle(tester, 3);
        await saveShot(tester, 'explore-${width.toInt()}');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('WCAG AA contrast for Filters bar and sheet', () {
    setUpAll(loadRealFonts);
    for (final spec in AtlasThemeSpec.all) {
      for (final (name, palette) in <(String, AtlasPalette)?>[
        if (spec.dark != null) ('${spec.id}-dark', spec.dark!),
        if (spec.light != null) ('${spec.id}-light', spec.light!),
      ].whereType<(String, AtlasPalette)>()) {
        testWidgets('filters controls meet WCAG AA: $name', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(412, 900);
          addTearDown(tester.view.reset);
          final controller = await pumpApp(tester);
          await tester.tap(find.text('Map').hitTestable());
          await settle(tester);
          activateSeveralFilters(controller);
          controller.setReceiver(ReceiverProfile.mobile);
          controller.setTerrain(TerrainPreset.rural);
          AppTheme.apply(palette);
          await settle(tester, 3);

          Future<ui.Image> snap() async => (await tester.runAsync(
            () => tester
                .renderObject<RenderRepaintBoundary>(
                  find.byKey(const ValueKey('filters-panel-shot')),
                )
                .toImage(),
          ))!;

          Future<void> check(
            ui.Image image,
            Finder finder,
            String label,
          ) async {
            expect(finder, findsWidgets, reason: '$label missing on $name');
            final data = (await tester.runAsync(
              () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
            ))!;
            final w = image.width;
            final rect = tester.getRect(finder.first);
            final counts = <int, int>{};
            final pixels = <Color>[];
            for (
              var y = rect.top.ceil() + 1;
              y < rect.bottom.floor() - 1;
              y++
            ) {
              for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
                if (x < 0 || y < 0 || x >= w || y >= image.height) continue;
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
            expect(pixels, isNotEmpty, reason: label);
            final bg = Color(
              counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key,
            );
            var best = 1.0;
            for (final c in pixels) {
              best = math.max(best, _contrast(c, bg));
            }
            expect(best, greaterThanOrEqualTo(4.5), reason: '$label on $name');
          }

          var image = await snap();
          await check(
            image,
            find.text('Filters').hitTestable(),
            'Filters button',
          );
          await check(image, find.text('Reset').hitTestable(), 'Reset');
          final badgeText = find.descendant(
            of: find.byKey(const ValueKey('filter-count-badge')),
            matching: find.byType(Text),
          );
          await check(image, badgeText, 'badge');
          await check(image, find.text('Amateur/Ham').hitTestable(), 'chip');

          await openSheet(tester);
          image = await snap();
          await check(image, find.text('Filters · 8 active'), 'sheet title');
          await check(image, find.text('LOCATION'), 'section label');
          await check(image, find.text('State'), 'State label');
          await check(
            image,
            find.descendant(
              of: find.byKey(const ValueKey('filter-state')),
              matching: find.text('Pennsylvania'),
            ),
            'State value',
          );
          await check(
            image,
            find.descendant(
              of: find.byKey(const ValueKey('filters-done')),
              matching: find.text('Done'),
            ),
            'Done',
          );
          await check(
            image,
            find.descendant(
              of: find.byKey(const ValueKey('filters-reset-all')),
              matching: find.text('Reset all'),
            ),
            'Reset all',
          );
          await scrollSheetTo(
            tester,
            find.byKey(const ValueKey('map-terrain')),
          );
          image = await snap();
          await check(image, find.text('Receiver'), 'Receiver label');
          await check(
            image,
            find.descendant(
              of: find.byKey(const ValueKey('map-receiver')),
              matching: find.text('Mobile whip'),
            ),
            'Receiver value',
          );
          await check(
            image,
            find.descendant(
              of: find.byKey(const ValueKey('map-terrain')),
              matching: find.text('Rural'),
            ),
            'Terrain value',
          );
        });
      }
    }
  });
}

double _contrast(Color a, Color b) {
  final l1 = _relLum(a);
  final l2 = _relLum(b);
  final bright = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (bright + 0.05) / (dark + 0.05);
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
