import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/features/explore/explore_page.dart';

import 'helpers/test_assets.dart';

Future<void> settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<AppController> createController() async {
  final root = Directory.systemTemp.createTempSync('ra_review6');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  final db = AppDatabase.memory();
  addTearDown(db.close);
  final services = await realServices(db, root, states: ['PA', 'NJ']);
  final c = AppController(services);
  await c.init();
  return c;
}

Future<AppController> launch(Map<String, Object?> saved) async {
  SharedPreferences.setMockInitialValues({
    AppController.lastViewKey: jsonEncode({'schemaVersion': 2, ...saved}),
  });
  return createController();
}

Future<void> show(
  WidgetTester tester,
  AppController c, [
  int frames = 40,
]) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(412, 892);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
  );
  await settle(tester, frames);
}

ScrollPosition explorePosition(WidgetTester tester) {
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

Future<Map<String, Object?>> savedJson() async {
  final prefs = await SharedPreferences.getInstance();
  return (jsonDecode(prefs.getString(AppController.lastViewKey)!) as Map)
      .cast<String, Object?>();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppController.debugPersistenceInTests = true;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => AppController.debugPersistenceInTests = false);

  testWidgets('Explore restores a saved offset beyond the first page', (
    tester,
  ) async {
    final c = await launch({
      'filter': {
        'stateCodes': ['PA'],
        'countyFips': ['42001'],
      },
      'exploreScroll': 9000.0,
    });
    expect(c.page.length, 40);
    final observed = <double?>[];
    c.addListener(() => observed.add(c.exploreScroll));

    await show(tester, c, 1);
    // The first page alone cannot reach the saved offset.
    expect(c.page.length, lessThan(c.total));
    expect(c.exploreScroll, 9000.0);

    await settle(tester, 60);
    final position = explorePosition(tester);
    expect(c.page.length, greaterThan(40));
    expect(position.pixels, closeTo(9000.0, 0.5));
    expect(position.maxScrollExtent, greaterThanOrEqualTo(9000.0));
    expect(c.exploreScroll, closeTo(9000.0, 0.5));
    expect(observed.every((v) => v == 9000.0), isTrue);

    await c.saveLastView();
    expect((await savedJson())['exploreScroll'], 9000.0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Explore clamps to the end when saved offset exceeds all rows', (
    tester,
  ) async {
    final c = await launch({
      'filter': {
        'stateCodes': ['PA'],
        'countyFips': ['42001'],
      },
      'exploreScroll': 1000000.0,
    });
    await show(tester, c, 1);
    expect(c.exploreScroll, 1000000.0);
    await settle(tester, 120);

    expect(c.total, greaterThan(40));
    expect(c.page.length, c.total);
    final position = explorePosition(tester);
    expect(position.pixels, greaterThan(0));
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
    expect(c.exploreScroll, closeTo(position.maxScrollExtent, 1));

    await c.saveLastView();
    expect(
      (await savedJson())['exploreScroll'] as num,
      closeTo(position.maxScrollExtent, 1),
    );
    expect(tester.takeException(), isNull);
  });

  Future<AppController> regionController(WidgetTester tester) async {
    final c = await createController();
    c.setRegions(stateCodes: ['PA', 'NJ'], countyFips: ['42001']);
    await show(tester, c, 4);
    return c;
  }

  testWidgets('Clear in the State picker clears states and their counties', (
    tester,
  ) async {
    final c = await regionController(tester);
    await tester.tap(
      find.byKey(const ValueKey('filters-button')).hitTestable(),
    );
    await settle(tester, 4);
    await tester.tap(find.byKey(const ValueKey('filter-state')));
    await settle(tester, 4);
    await tester.tap(find.byKey(const ValueKey('pick-clear')));
    await settle(tester, 4);

    expect(c.filter.states, isEmpty);
    expect(c.filter.counties, isEmpty);
    await tester.tap(find.byKey(const ValueKey('pick-done')));
    await settle(tester, 4);
    expect(find.text('All states'), findsWidgets);

    // Choosing a county with no state still selects that county's state.
    c.toggleCounty('42001');
    await settle(tester, 4);
    expect(c.filter.states, ['PA']);
    expect(c.filter.counties, ['42001']);
    await c.saveLastView();
  });

  testWidgets('Explore count line summarizes several selected regions', (
    tester,
  ) async {
    final c = await createController();
    c.setRegions(stateCodes: ['PA'], countyFips: ['42001']);
    await show(tester, c, 4);
    String label() => tester
        .widget<Text>(find.byKey(const ValueKey('explore-region-label')))
        .data!;
    expect(label(), 'Adams County, PA');

    c.setRegions(stateCodes: ['PA'], countyFips: ['42001', '42003', '42005']);
    await settle(tester, 3);
    expect(label(), 'Adams County, PA + 2 more');

    c.setRegions(stateCodes: ['PA', 'NJ']);
    await settle(tester, 3);
    expect(label(), 'Pennsylvania + 1 more');
    await c.saveLastView();
  });

  testWidgets('search outside the State filter offers a temporary override', (
    tester,
  ) async {
    final c = await createController();
    c.setRegions(stateCodes: ['NJ']);
    await show(tester, c, 4);

    await tester.enterText(
      find.byKey(const ValueKey('explore-search')),
      'Lancaster, PA',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester, 4);

    expect(
      find.text('Lancaster, PA is outside your State filter.'),
      findsOneWidget,
    );
    final filteredTotal = c.total;
    expect(c.page.any((r) => r.stateCode == 'PA'), isFalse);
    expect(c.filter.states, ['NJ']);

    await tester.tap(find.byKey(const ValueKey('explore-search-all-states')));
    await settle(tester, 4);
    expect(c.searchingAcrossStates, isTrue);
    expect(c.total, greaterThan(filteredTotal));
    expect(c.page.any((r) => r.stateCode == 'PA'), isTrue);
    expect(c.filter.states, ['NJ']);
    expect(find.byKey(const ValueKey('chip-state')), findsOneWidget);

    await c.saveLastView();
    final saved = (await savedJson())['filter'] as Map;
    expect(saved['stateCodes'], ['NJ']);

    await tester.tap(find.text('Undo'));
    await settle(tester, 4);
    expect(c.searchingAcrossStates, isFalse);
    expect(c.total, filteredTotal);
    expect(c.filter.states, ['NJ']);

    await tester.tap(find.byKey(const ValueKey('explore-search-all-states')));
    await settle(tester, 4);
    c.updateFilter(c.filter.copyWith(text: 'Trenton, NJ'));
    await settle(tester, 4);
    expect(c.searchingAcrossStates, isFalse);
    expect(
      find.byKey(const ValueKey('explore-outside-state-hint')),
      findsNothing,
    );
    expect(c.filter.states, ['NJ']);
    await c.saveLastView();
  });
}
