import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/app_services.dart';
import 'package:radio_atlas/core/network/connectivity_probe.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/features/legal/terms.dart';
import 'package:radio_atlas/features/settings/settings_page.dart';
import 'package:radio_atlas/features/setup/first_launch_setup_page.dart';
import 'package:radio_atlas/features/shell/home_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_assets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Terms.debugBypassInTests = false;
    Terms.debugVersionOverride = null;
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    Terms.debugBypassInTests = true;
    Terms.debugVersionOverride = null;
  });

  Future<AppController> controller({
    bool existing = false,
    bool offline = true,
  }) async {
    final root = Directory.systemTemp.createTempSync('ra_terms');
    final db = AppDatabase.memory();
    final c = <AppController>[];
    addTearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      for (final item in c) {
        item.dispose();
      }
      db.close();
      root.deleteSync(recursive: true);
    });
    final AppServices services;
    if (existing) {
      services = await realServices(db, root, states: const ['DE']);
    } else {
      await CatalogSeeder.seedNationwideOnly(db, loadIndex(), loadStateFile);
      services = await AppServices.fromParts(
        db: db,
        root: root,
        index: loadIndex(),
        loadState: loadStateFile,
        networkGate: NetworkGate(strictOffline: offline),
        connectivityProbe: FakeConnectivityProbe(
          offline ? NetworkStatus.offline : NetworkStatus.wifiUnmetered,
        ),
        usePlaceholderTiles: true,
      );
    }
    final result = AppController(services);
    c.add(result);
    await result.init();
    return result;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(WidgetTester tester, AppController c) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: c,
        child: RadioAtlasApp(key: UniqueKey()),
      ),
    );
    await settle(tester);
  }

  final notice = find.byKey(const ValueKey('terms-notice'));

  testWidgets('blocks first launch until the user agrees', (tester) async {
    final c = (await tester.runAsync(() => controller()))!;
    await show(tester, c);

    expect(notice, findsOneWidget);
    expect(find.text('Before you start'), findsOneWidget);
    expect(find.byType(FirstLaunchSetupPage), findsNothing);
    expect(find.byType(HomeShell), findsNothing);
    expect(find.textContaining('DRAFT'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(Terms.acceptedVersionKey), isNull);

    await tester.ensureVisible(find.byKey(const ValueKey('terms-notice-read')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('terms-notice-read')));
    await settle(tester);
    expect(find.byType(TermsPage), findsOneWidget);
    expect(
      find.textContaining('17. App stores.', findRichText: true),
      findsOneWidget,
    );
    Navigator.of(tester.element(find.byType(TermsPage))).pop();
    await settle(tester);
    expect(notice, findsOneWidget);
    expect(find.byType(FirstLaunchSetupPage), findsNothing);

    await tester.tap(find.byKey(const ValueKey('terms-agree')));
    await settle(tester);
    expect(notice, findsNothing);
    expect(find.byType(FirstLaunchSetupPage), findsOneWidget);
    expect(prefs.getString(Terms.acceptedVersionKey), Terms.currentVersion);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('changing the terms version asks again', (tester) async {
    SharedPreferences.setMockInitialValues({
      Terms.acceptedVersionKey: Terms.currentVersion,
    });
    final c = (await tester.runAsync(() => controller(existing: true)))!;
    await show(tester, c);
    expect(notice, findsNothing);
    expect(find.byType(HomeShell), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    Terms.debugVersionOverride = 'future-version';
    await show(tester, c);
    expect(notice, findsOneWidget);
    expect(find.byType(HomeShell), findsNothing);

    await tester.tap(find.byKey(const ValueKey('terms-agree')));
    await settle(tester);
    expect(find.byType(HomeShell), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(Terms.acceptedVersionKey), 'future-version');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('existing user sees the notice once after upgrading', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'map_style': 'topo'});
    final c = (await tester.runAsync(() => controller(existing: true)))!;
    expect(c.services.needsFirstLaunchSetup, isFalse);
    await show(tester, c);
    expect(notice, findsOneWidget);
    expect(find.byType(HomeShell), findsNothing);

    await tester.tap(find.byKey(const ValueKey('terms-agree')));
    await settle(tester);
    expect(notice, findsNothing);
    expect(find.byType(HomeShell), findsOneWidget);
    expect(c.loadedStates, {'DE'});

    await tester.pumpWidget(const SizedBox());
    await show(tester, c);
    expect(notice, findsNothing);
    expect(find.byType(HomeShell), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Exit closes the app without accepting the terms', (
    tester,
  ) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final c = (await tester.runAsync(() => controller()))!;
    await show(tester, c);
    await tester.tap(find.byKey(const ValueKey('terms-exit')));
    await settle(tester);

    expect(calls, contains('SystemNavigator.pop'));
    expect(notice, findsOneWidget);
    expect(find.byType(FirstLaunchSetupPage), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(Terms.acceptedVersionKey), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Settings About opens the full offline terms beside privacy', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      Terms.acceptedVersionKey: Terms.currentVersion,
      'strict_offline': true,
    });
    final c = (await tester.runAsync(() => controller(existing: true)))!;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: c,
        child: MaterialApp(
          theme: AppTheme.build(c.activePalette),
          home: const SettingsPage(),
        ),
      ),
    );
    await settle(tester);
    final terms = find.byKey(const ValueKey('settings-terms'));
    await tester.scrollUntilVisible(
      terms,
      400,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(terms);
    await settle(tester);
    expect(find.byKey(const ValueKey('settings-privacy')), findsOneWidget);
    await tester.tap(terms);
    await settle(tester);

    expect(find.byType(TermsPage), findsOneWidget);
    final bundled = await tester.runAsync(
      () => rootBundle.loadString(Terms.termsAsset),
    );
    expect(bundled, startsWith('# Radio Atlas Terms of Use\n'));
    expect(bundled, isNot(contains('DRAFT')));
    expect(
      find.textContaining('1. Who we are.', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('17. App stores.', findRichText: true),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('online state picker offers nationwide-only setup', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      Terms.acceptedVersionKey: Terms.currentVersion,
    });
    final c = (await tester.runAsync(() => controller(offline: false)))!;
    await show(tester, c);
    final button = find.byKey(const ValueKey('setup-footer-nationwide-only'));
    expect(button.hitTestable(), findsOneWidget);
    await tester.tap(button);
    await settle(tester);
    expect(c.services.needsFirstLaunchSetup, isFalse);
    expect(c.loadedStates, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  for (final old in ['street', 'dark', 'satellite']) {
    test('saved $old map selection migrates to USGS Topo', () async {
      SharedPreferences.setMockInitialValues({
        'map_style': old,
        Terms.acceptedVersionKey: Terms.currentVersion,
        AppController.autoUpdateModeKey: 'off',
      });
      final c = await controller(existing: true);
      expect(c.mapStyle.name, 'topo');
      expect(c.mapStyle.url, contains('USGSTopo'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('map_style'), 'topo');
    });
  }
}
