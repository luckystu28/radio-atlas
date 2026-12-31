import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/features/detail/frequency_detail_sheet.dart';
import 'package:radio_atlas/features/explore/explore_page.dart';
import 'package:radio_atlas/features/settings/appearance_section.dart';

import 'filters_panel_test.dart' show openSheet, scrollSheetTo, settle;
import 'helpers/test_assets.dart';

double _contrast(Color fg, Color bg) {
  final l1 = fg.computeLuminance();
  final l2 = bg.computeLuminance();
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

Future<AppController> _createController({
  List<String> states = const ['PA'],
  Map<String, Object?>? savedView,
}) async {
  SharedPreferences.setMockInitialValues(
    savedView == null
        ? {}
        : {
            AppController.lastViewKey: jsonEncode({
              'schemaVersion': 2,
              ...savedView,
            }),
          },
  );
  final root = Directory.systemTemp.createTempSync('ra_phase_a');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  final db = AppDatabase.memory();
  addTearDown(db.close);
  final services = await realServices(db, root, states: states);
  final c = AppController(services);
  await c.init();
  return c;
}

ScrollPosition _explorePosition(WidgetTester tester) {
  final list = tester.widget<ListView>(
    find.descendant(
      of: find.byType(ExplorePage),
      matching: find.byWidgetPredicate(
        (w) => w is ListView && w.controller != null,
      ),
    ),
  );
  return list.controller!.position;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppController.debugPersistenceInTests = true;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => AppController.debugPersistenceInTests = false);

  testWidgets('Explore scroll restore caps loaded rows and clamps jump', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 892);
    addTearDown(tester.view.reset);

    // PA has ~46k rows, far above ExplorePage.maxRestoreRows (2,000).
    final c = await _createController(
      states: const ['PA'],
      savedView: {
        'filter': {
          'stateCodes': ['PA'],
        },
        'exploreScroll': 5000000.0,
      },
    );
    expect(c.total, greaterThan(ExplorePage.maxRestoreRows));

    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
    );
    await settle(tester, 120);

    expect(c.page.length, lessThanOrEqualTo(ExplorePage.maxRestoreRows));
    expect(c.page.length, ExplorePage.maxRestoreRows);
    final pos = _explorePosition(tester);
    expect(pos.pixels, closeTo(pos.maxScrollExtent, 1.0));
    expect(c.exploreScroll, closeTo(pos.maxScrollExtent, 1.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Explore scroll restore cancels when the user scrolls', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 892);
    addTearDown(tester.view.reset);

    final c = await _createController(
      states: const ['PA'],
      savedView: {
        'filter': {
          'stateCodes': ['PA'],
        },
        'exploreScroll': 200000.0,
      },
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // User drags the list while restore is still loading pages.
    final listFinder = find.descendant(
      of: find.byType(ExplorePage),
      matching: find.byType(ListView),
    );
    await tester.drag(listFinder.first, const Offset(0, -180));
    await settle(tester, 20);

    final pos = _explorePosition(tester);
    // Restore was cancelled before loading all 2,000 rows or jumping to 200k.
    expect(c.page.length, lessThan(ExplorePage.maxRestoreRows));
    expect(pos.pixels, lessThan(2000));
    expect(c.exploreScroll, closeTo(pos.pixels, 1.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Settings brightness helper text has at least sectionGap before next card',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 1400);
      addTearDown(tester.view.reset);

      final c = await _createController(states: const ['DE']);
      await c.setTheme(
        AtlasThemeSpec.all
            .firstWhere((s) => s.dark != null && s.light != null)
            .id,
      );
      c.setLastTab(4);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
      );
      await settle(tester, 4);

      final appearanceFinder = find.byType(AppearanceSection);
      final cardFinder = find.byKey(const ValueKey('remember-last-view'));
      expect(appearanceFinder, findsOneWidget);
      expect(cardFinder, findsOneWidget);
      expect(
        find.textContaining('has dark and light versions.'),
        findsOneWidget,
      );

      final appearanceRect = tester.getRect(appearanceFinder);
      final cardRect = tester.getRect(cardFinder);
      expect(
        cardRect.top - appearanceRect.bottom,
        greaterThanOrEqualTo(AppTheme.sectionGap),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Explore search-to-bar gap matches header-to-search and count row never overlaps scrolled list',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.reset);

      final c = await _createController(states: const ['DE']);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
      );
      await settle(tester, 4);

      final header = tester.getRect(
        find.byKey(const ValueKey('explore-header')),
      );
      final search = tester.getRect(
        find.byKey(const ValueKey('explore-search')),
      );
      final bar = tester.getRect(
        find.byKey(const ValueKey('atlas-filter-bar')),
      );
      final count = tester.getRect(find.byKey(const ValueKey('explore-count')));

      expect(
        bar.top - search.bottom,
        closeTo(search.top - header.bottom, 0.01),
      );

      // Scroll down and verify the list viewport stays strictly below the count row.
      final listFinder = find.descendant(
        of: find.byType(ExplorePage),
        matching: find.byType(ListView),
      );
      final listRect = tester.getRect(listFinder.first);
      expect(listRect.top, greaterThan(count.bottom));

      await tester.drag(listFinder.first, const Offset(0, -600));
      await settle(tester, 4);
      expect(_explorePosition(tester).pixels, greaterThan(0));
      expect(tester.getRect(listFinder.first).top, greaterThan(count.bottom));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Filters sheet section headings stand out, pass WCAG AA on all 8 themes, and do not overflow at 320px @ 1.3x',
    (tester) async {
      // WCAG AA contrast check across all 8 palettes.
      final palettes = <(String, AtlasPalette)>[
        for (final spec in AtlasThemeSpec.all) ...[
          if (spec.dark != null) ('${spec.id}-dark', spec.dark!),
          if (spec.light != null) ('${spec.id}-light', spec.light!),
        ],
      ];
      expect(palettes.length, 8);
      for (final (name, p) in palettes) {
        expect(
          _contrast(p.textPrimary, p.surface),
          greaterThanOrEqualTo(4.5),
          reason: name,
        );
      }

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final c = await _createController(states: const ['DE']);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
      );
      await settle(tester, 4);
      await openSheet(tester);

      final location = tester.widget<Text>(find.text('LOCATION'));
      expect(location.style?.fontSize, greaterThanOrEqualTo(14.0));
      expect(location.style?.fontWeight, FontWeight.w800);

      for (final heading in [
        'LOCATION',
        'CHANNELS',
        'FREQUENCY RANGE',
        'RADIO',
        'SHOW ONLY',
      ]) {
        await scrollSheetTo(tester, find.text(heading));
        expect(find.text(heading), findsOneWidget, reason: heading);
        expect(tester.takeException(), isNull, reason: heading);
      }
    },
  );

  testWidgets(
    'Channel detail sheet has clear spacing between tag chips and action buttons',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 892);
      addTearDown(tester.view.reset);

      final c = await _createController(states: const ['DE']);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
      );
      await settle(tester, 4);

      final record = c.page.first;
      unawaited(
        showFrequencyDetail(tester.element(find.byType(ExplorePage)), record),
      );
      await settle(tester, 4);

      final tags = tester.getRect(
        find.byKey(const ValueKey('detail-tag-chips')),
      );
      final buttons = tester.getRect(
        find.byKey(const ValueKey('detail-action-buttons')),
      );
      expect(
        buttons.top - tags.bottom,
        greaterThanOrEqualTo(AppTheme.sectionGap),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
