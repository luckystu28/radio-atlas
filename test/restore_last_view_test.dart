import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/app_services.dart';
import 'package:radio_atlas/core/geo/geo_math.dart';
import 'package:radio_atlas/core/rf/receiver_profile.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/query_filter.dart';
import 'package:radio_atlas/features/map/map_page.dart';
import 'package:radio_atlas/widgets/filter_bar.dart';

import 'helpers/test_assets.dart';

late Directory root;
late AppServices services;

Future<void> settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A fresh controller over the same services, like a cold start.
Future<AppController> launch() async {
  final c = AppController(services);
  await c.init();
  return c;
}

Future<void> showApp(WidgetTester tester, AppController c) async {
  await tester.pumpWidget(
    ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
  );
  await settle(tester);
}

Future<SharedPreferences> prefs() => SharedPreferences.getInstance();

Future<Map<String, Object?>> savedJson() async {
  final raw = (await prefs()).getString(AppController.lastViewKey);
  expect(raw, isNotNull);
  return (jsonDecode(raw!) as Map).cast<String, Object?>();
}

void setEverything(AppController c) {
  c.setRegion(stateCode: 'PA');
  c.updateFilter(
    c.filter
        .copyWith(
          text: 'fire',
          serviceType: 'Amateur/Ham',
          hardwareProfile: HardwareProfile.analogFmHandheld,
          signalMode: SignalModeFilter.fm,
          minHz: 144e6,
          maxHz: 148e6,
          favoritesOnly: true,
          receivableOnly: true,
          includeNationwide: false,
          origin: c.observer,
        )
        .withRepeaterFilter(RepeaterFilter.repeatersWithTone),
  );
  c.setReceiver(ReceiverProfile.mobile);
  c.setTerrain(TerrainPreset.rural);
  c.rememberCamera(const GeoPoint(40.5, -77.5), 8.25);
  c.setLastTab(1);
  c.rememberExploreScroll(320);
}

void expectEverything(AppController c) {
  final f = c.filter;
  expect(f.stateCode, 'PA');
  expect(f.text, 'fire');
  expect(f.serviceType, 'Amateur/Ham');
  expect(f.hardwareProfile, HardwareProfile.analogFmHandheld);
  expect(f.signalMode, SignalModeFilter.fm);
  expect(f.minHz, 144e6);
  expect(f.maxHz, 148e6);
  expect(f.favoritesOnly, isTrue);
  expect(f.receivableOnly, isTrue);
  expect(f.includeNationwide, isFalse);
  expect(f.repeaterFilter, RepeaterFilter.repeatersWithTone);
  expect(c.receiver.kind, ReceiverKind.mobileWhip);
  expect(c.terrain, TerrainPreset.rural);
  expect(c.mapCenter?.latitude, 40.5);
  expect(c.mapCenter?.longitude, -77.5);
  expect(c.mapZoom, 8.25);
  expect(c.lastTab, 1);
  expect(c.exploreScroll, 320);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    AppController.debugPersistenceInTests = true;
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('ra_restore_view');
    services = await realServices(
      AppDatabase.memory(),
      root,
      states: ['DE', 'PA'],
    );
  });
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('round trip keeps every saved field', () async {
    final c = await launch();
    setEverything(c);
    final county = services.counties.firstWhere((x) => x.stateCode == 'PA');
    c.setRegion(stateCode: 'PA', countyFips: county.countyFips);
    await c.saveLastView();

    final json = await savedJson();
    expect(json['schemaVersion'], 2);

    final again = await launch();
    expectEverything(again);
    expect(again.filter.countyFips, county.countyFips);
    expect(again.total, c.total);
  });

  test('saves are debounced after changes', () async {
    final c = await launch();
    // Let the save scheduled by startup finish, then start from a clean slate.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await (await prefs()).remove(AppController.lastViewKey);
    c.updateFilter(c.filter.copyWith(serviceType: 'Marine'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect((await prefs()).getString(AppController.lastViewKey), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final filter = (await savedJson())['filter'] as Map;
    expect(filter['serviceTypes'], ['Marine']);
  });

  test('corrupt, unreadable and unknown-version payloads fall back', () async {
    for (final raw in [
      '{not json',
      '[]',
      '{"schemaVersion": 99, "tab": "map"}',
      '{"schemaVersion": "2"}',
      '{"tab": "map"}',
    ]) {
      SharedPreferences.setMockInitialValues({
        AppController.lastViewKey: raw,
      });
      final c = await launch();
      expect(c.lastTab, 0, reason: raw);
      expect(c.filter.stateCode, isNull, reason: raw);
      expect(c.filter.serviceType, isNull, reason: raw);
      expect(c.receiver.kind, ReceiverKind.handheldRubberDuck, reason: raw);
    }
  });

  test('invalid fields fall back one by one', () async {
    SharedPreferences.setMockInitialValues({
      AppController.lastViewKey: jsonEncode({
        'schemaVersion': 2,
        'tab': 'nowhere',
        'search': 12,
        'filter': {
          'serviceTypes': ['Marine'],
          'hardwareProfiles': ['notAProfile'],
          'signalModes': 'fm',
          'minHz': -5,
          'maxHz': 'abc',
          'favoritesOnly': 'yes',
          'includeNationwide': false,
        },
        'map': {
          'latitude': 500,
          'longitude': -77,
          'zoom': 8,
          'receiver': 'nope',
          'terrain': 'rural',
        },
        'exploreScroll': -4,
      }),
    });
    final c = await launch();
    expect(c.lastTab, 0);
    expect(c.filter.text, isNull);
    expect(c.filter.serviceType, 'Marine');
    expect(c.filter.hardwareProfile, isNull);
    expect(c.filter.signalMode, isNull);
    expect(c.filter.minHz, isNull);
    expect(c.filter.maxHz, isNull);
    expect(c.filter.favoritesOnly, isFalse);
    expect(c.filter.includeNationwide, isFalse);
    expect(c.mapCenter, isNull);
    expect(c.receiver.kind, ReceiverKind.handheldRubberDuck);
    expect(c.terrain, TerrainPreset.rural);
    expect(c.exploreScroll, isNull);
  });

  test('saved State or County missing from the catalog is dropped', () async {
    SharedPreferences.setMockInitialValues({
      AppController.lastViewKey: jsonEncode({
        'schemaVersion': 2,
        'filter': {
          'stateCodes': ['ZZ'],
          'countyFips': ['99999'],
          'serviceTypes': ['Marine'],
        },
      }),
    });
    var c = await launch();
    expect(c.filter.stateCode, isNull);
    expect(c.filter.countyFips, isNull);
    expect(c.filter.serviceType, 'Marine');

    // A county from another state is dropped, the state is kept.
    final de = services.counties.firstWhere((x) => x.stateCode == 'DE');
    SharedPreferences.setMockInitialValues({
      AppController.lastViewKey: jsonEncode({
        'schemaVersion': 2,
        'filter': {
          'stateCodes': ['PA'],
          'countyFips': [de.countyFips],
        },
      }),
    });
    c = await launch();
    expect(c.filter.stateCode, 'PA');
    expect(c.filter.countyFips, isNull);
  });

  test('version 1 single-value payload migrates', () async {
    final county = services.counties.firstWhere((x) => x.stateCode == 'PA');
    SharedPreferences.setMockInitialValues({
      AppController.lastViewKey: jsonEncode({
        'schemaVersion': 1,
        'tab': 3,
        'search': 'ems',
        'stateCode': 'PA',
        'countyFips': county.countyFips,
        'serviceType': 'Amateur/Ham',
        'hardwareProfile': 'gmrsFrs',
        'signalMode': 'dmr',
        'repeatersOnly': true,
      }),
    });
    final c = await launch();
    expect(c.lastTab, 3);
    expect(c.filter.text, 'ems');
    expect(c.filter.stateCode, 'PA');
    expect(c.filter.countyFips, county.countyFips);
    expect(c.filter.serviceType, 'Amateur/Ham');
    expect(c.filter.hardwareProfile, HardwareProfile.gmrsFrs);
    expect(c.filter.signalMode, SignalModeFilter.dmr);
    expect(c.filter.repeatersOnly, isTrue);
  });

  test('toggle off starts fresh and clears saved view data', () async {
    var c = await launch();
    expect(c.rememberLastView, isTrue);
    setEverything(c);
    await c.saveLastView();
    await c.setRememberLastView(false);
    expect((await prefs()).getString(AppController.lastViewKey), isNull);
    c.setLastTab(2);
    await c.saveLastView();
    expect((await prefs()).getString(AppController.lastViewKey), isNull);

    c = await launch();
    expect(c.rememberLastView, isFalse);
    expect(c.lastTab, 0);
    expect(c.filter.stateCode, isNull);
    expect(c.filter.text, isNull);

    await c.setRememberLastView(true);
    expect((await prefs()).getBool(AppController.rememberLastViewKey), isTrue);
  });

  test('Reset all and the bar Reset clear the saved filters', () async {
    for (final mapControls in [false, true]) {
      SharedPreferences.setMockInitialValues({});
      final c = await launch();
      setEverything(c);
      await c.saveLastView();
      resetAllFilters(c, includeMapControls: mapControls);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final saved = await savedJson();
      final filter = (saved['filter'] as Map).cast<String, Object?>();
      expect(filter['stateCodes'], isEmpty);
      expect(filter['countyFips'], isEmpty);
      expect(filter['serviceTypes'], isEmpty);
      expect(filter['hardwareProfiles'], isEmpty);
      expect(filter['signalModes'], isEmpty);
      expect(filter['minHz'], isNull);
      expect(filter['favoritesOnly'], isFalse);
      expect(filter['receivableOnly'], isFalse);
      expect(filter['repeatersOnly'], isFalse);
      expect(filter['includeNationwide'], isTrue);
      // Search text is kept by Reset, and so is the saved search.
      expect(saved['search'], 'fire');

      final again = await launch();
      expect(again.filter.stateCode, isNull);
      expect(again.filter.serviceType, isNull);
      expect(again.filter.text, 'fire');
    }
  });

  testWidgets('restored tab opens on launch with badge and chips', (
    tester,
  ) async {
    final c = await launch();
    setEverything(c);
    await c.saveLastView();

    final again = await launch();
    await showApp(tester, again);
    expect(find.byType(MapPage), findsOneWidget);
    final badge = find.byKey(const ValueKey('filter-count-badge')).hitTestable();
    expect(badge, findsOneWidget);
    final chips = activeFilterChips(
      again,
      showMapControls: true,
    );
    expect(
      tester.widget<Text>(
        find.descendant(of: badge, matching: find.byType(Text)),
      ).data,
      '${chips.length}',
    );
    expect(find.byKey(const ValueKey('active-filter-chips')), findsOneWidget);
    expect(find.byKey(const ValueKey('chip-state')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restored Explore shows the saved search text', (tester) async {
    final c = await launch();
    c.updateFilter(c.filter.copyWith(text: 'sheriff'));
    c.setLastTab(0);
    await c.saveLastView();
    final again = await launch();
    await showApp(tester, again);
    expect(find.widgetWithText(TextField, 'sheriff'), findsOneWidget);
  });

  testWidgets('lifecycle pause saves immediately', (tester) async {
    final c = await launch();
    await showApp(tester, c);
    c.updateFilter(c.filter.copyWith(serviceType: 'Marine'));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    final filter = (await savedJson())['filter'] as Map;
    expect(filter['serviceTypes'], ['Marine']);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('Settings toggle is shown and switches the preference', (
    tester,
  ) async {
    final c = await launch();
    c.setLastTab(4);
    await showApp(tester, c);
    final toggle = find.byKey(const ValueKey('remember-last-view'));
    await tester.scrollUntilVisible(
      toggle,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await settle(tester, 3);
    expect(toggle, findsOneWidget);
    expect(find.text('Remember last view and filters'), findsOneWidget);
    await tester.tap(toggle);
    await settle(tester, 3);
    expect(c.rememberLastView, isFalse);
    expect(
      (await prefs()).getBool(AppController.rememberLastViewKey),
      isFalse,
    );
  });
}
