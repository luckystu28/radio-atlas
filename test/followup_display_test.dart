import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/app_services.dart';
import 'package:radio_atlas/core/network/connectivity_probe.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/catalog/state_pack_downloader.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/packs/map_style.dart';
import 'package:radio_atlas/features/legal/terms.dart';
import 'package:radio_atlas/features/map/map_page.dart';
import 'package:radio_atlas/features/settings/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_assets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final pubVersion = File('pubspec.yaml')
      .readAsLinesSync()
      .firstWhere((line) => line.startsWith('version:'))
      .split(':')
      .last
      .trim();

  void mockPackage(String version, String build) {
    PackageInfo.setMockInitialValues(
      appName: 'Radio Atlas',
      packageName: 'com.radioatlas.radio_atlas',
      version: version,
      buildNumber: build,
      buildSignature: '',
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({
      Terms.acceptedVersionKey: Terms.currentVersion,
      AppController.autoUpdateModeKey: 'off',
    });
    mockPackage(pubVersion.split('+').first, pubVersion.split('+').last);
  });

  tearDown(() {
    Terms.debugBypassInTests = true;
    mockPackage(pubVersion.split('+').first, pubVersion.split('+').last);
  });

  Future<AppController> makeController(
    WidgetTester tester, {
    List<String> states = const ['DE'],
  }) async {
    final root = Directory.systemTemp.createTempSync('ra_followup');
    final db = AppDatabase.memory();
    AppController? controller;
    addTearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      controller?.dispose();
      db.close();
      root.deleteSync(recursive: true);
    });
    await tester.runAsync(() async {
      final index = loadIndex();
      AppServices services;
      if (states.isEmpty) {
        await CatalogSeeder.seedSelectedStates(
          db,
          index,
          const [],
          loadStateFile,
        );
        services = await AppServices.fromParts(
          db: db,
          root: root,
          index: index,
          loadState: loadStateFile,
          networkGate: NetworkGate(strictOffline: false),
          connectivityProbe: FakeConnectivityProbe(NetworkStatus.wifiUnmetered),
          usePlaceholderTiles: true,
        );
      } else {
        await CatalogSeeder.seedSelectedStates(
          db,
          index,
          states,
          loadStateFile,
          versionOverride: '2027.01.03',
        );
        services = await AppServices.fromParts(
          db: db,
          root: root,
          index: index,
          loadState: loadStateFile,
          usePlaceholderTiles: true,
        );
      }
      controller = AppController(services);
      await controller!.init();
    });
    return controller!;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> showSettings(WidgetTester tester, AppController c) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 10000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: c,
        child: MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.build(c.activePalette),
          home: const SettingsPage(),
        ),
      ),
    );
    await settle(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-app-version')),
      500,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await settle(tester);
  }

  testWidgets('About reads the installed app version from package info', (
    tester,
  ) async {
    final c = await makeController(tester);
    await showSettings(tester, c);
    expect(find.text('Version ${pubVersion.split('+').first}'), findsOneWidget);
    expect(find.text('Version 1.3.0'), findsNothing);

    mockPackage('9.8.7', '42');
    await showSettings(tester, c);
    expect(find.text('Version 9.8.7'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Data date follows downloaded states and marks mixed versions', (
    tester,
  ) async {
    final c = await makeController(tester, states: const ['DE', 'MD']);
    final db = c.services.db;
    final bundled = c.services.index.version;
    expect(bundled, isNot('2027.01.03'));

    await showSettings(tester, c);
    expect(find.text('Data date 2027.01.03'), findsOneWidget);
    expect(find.text('Data date $bundled'), findsNothing);
    expect(
      find.textContaining('downloadable states, maps and estimated range'),
      findsOneWidget,
    );
    expect(find.textContaining('county packs'), findsNothing);

    // Simulate a database from before per-state versions were recorded.
    db.raw.execute("DELETE FROM meta WHERE key LIKE 'state_version_%'");
    await tester.runAsync(
      () => CatalogSeeder.replaceStatesInPlace(
        db,
        c.services.index,
        ['DE'],
        loadStateFile,
        versionOverride: '2027.01.10',
      ),
    );
    expect(db.getMeta(CatalogSeeder.stateVersionKey('DE')), '2027.01.10');
    expect(db.getMeta(CatalogSeeder.stateVersionKey('MD')), '2027.01.03');
    await showSettings(tester, c);
    expect(find.text('Data date 2027.01.10 (mixed)'), findsOneWidget);
    expect(
      find.textContaining(
        'Downloaded states range from 2027.01.03 to 2027.01.10.',
      ),
      findsOneWidget,
    );

    await tester.runAsync(() => c.deletePack('state-MD'));
    await showSettings(tester, c);
    expect(find.text('Data date 2027.01.10'), findsOneWidget);

    await tester.runAsync(() => c.deletePack('state-DE'));
    expect(db.loadedStates(), isEmpty);
    await showSettings(tester, c);
    expect(find.text('Data date $bundled'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Data date falls back to the bundled index when no states load', (
    tester,
  ) async {
    final c = await makeController(tester, states: const []);
    c.services.db.setMeta(CatalogSeeder.versionKey, '2020.01.01');
    await showSettings(tester, c);
    expect(find.text('Data date ${c.services.index.version}'), findsOneWidget);
    expect(find.text('Data date 2020.01.01'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'installing a state later records its downloaded catalog version',
    () async {
      final root = Directory.systemTemp.createTempSync('ra_later_state');
      final db = AppDatabase.memory();
      addTearDown(() {
        db.close();
        root.deleteSync(recursive: true);
      });
      final index = loadIndex();
      await CatalogSeeder.seedSelectedStates(
        db,
        index,
        const [],
        loadStateFile,
      );
      final downloader = StatePackDownloader(
        rootDir: root,
        networkGate: NetworkGate(),
      );
      final services = await AppServices.fromParts(
        db: db,
        root: root,
        index: index,
        loadState: loadStateFile,
        downloader: downloader,
        usePlaceholderTiles: true,
      );
      downloader.cacheDir.createSync(recursive: true);
      File('${downloader.cacheDir.path}/state-DE.version')
          .writeAsStringSync('2027.02.01');

      await services.packManager.installPack('state-DE', downloadTiles: false);
      expect(db.getMeta(CatalogSeeder.stateVersionKey('DE')), '2027.02.01');
      expect(CatalogSeeder.dataDate(db, index.version).label, '2027.02.01');

      await services.packManager.deletePack('state-DE');
      expect(db.getMeta(CatalogSeeder.stateVersionKey('DE')), isNull);
      expect(downloader.cachedStateVersion('DE'), isNull);
      expect(CatalogSeeder.dataDate(db, index.version).label, index.version);
    },
  );

  for (final offline in [false, true]) {
    testWidgets(
      'notice links open Terms of Use and Privacy Policy (offline: $offline)',
      (tester) async {
        Terms.debugBypassInTests = false;
        SharedPreferences.setMockInitialValues({
          AppController.autoUpdateModeKey: 'off',
          'strict_offline': offline,
        });
        final opened = <Object?>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          Terms.externalLinks,
          (call) async {
            opened.add((call.arguments as Map)['url']);
            return true;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            Terms.externalLinks,
            null,
          ),
        );

        final c = await makeController(tester, states: const []);
        expect(c.strictOffline, offline);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 700);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
        );
        await settle(tester);

        expect(find.byKey(const ValueKey('terms-notice')), findsOneWidget);
        final texts = tester
            .widgetList<RichText>(find.byType(RichText))
            .map((w) => w.text.toPlainText())
            .join(' ');
        expect(texts, isNot(contains('https://')));
        expect(
          texts,
          contains(
            'you agree to the Terms of Use. The Privacy Policy explains',
          ),
        );

        final terms = find.byKey(const ValueKey('terms-notice-read'));
        await tester.ensureVisible(terms);
        await settle(tester);
        await tester.tap(terms);
        await settle(tester);
        expect(find.byType(TermsPage), findsOneWidget);
        Navigator.of(tester.element(find.byType(TermsPage))).pop();
        await settle(tester);

        final privacy = find.byKey(const ValueKey('terms-notice-privacy'));
        await tester.ensureVisible(privacy);
        await settle(tester);
        await tester.tap(privacy);
        await settle(tester);
        if (offline) {
          expect(opened, isEmpty);
          expect(find.byType(AlertDialog), findsOneWidget);
          await tester.tap(find.text('Close'));
          await settle(tester);
        } else {
          expect(opened, [Terms.privacyUrl]);
        }
        expect(find.byKey(const ValueKey('terms-notice')), findsOneWidget);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(Terms.acceptedVersionKey), isNull);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('map hides the layer picker when only Topo is available', (
    tester,
  ) async {
    final c = await makeController(tester);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: c,
        child: MaterialApp(
          theme: AppTheme.build(c.activePalette),
          home: const MapPage(),
        ),
      ),
    );
    await settle(tester);
    expect(MapStyle.values, [MapStyle.topo]);
    expect(find.byTooltip('Map style'), findsNothing);
    expect(find.byIcon(Icons.layers), findsNothing);
    expect(find.byTooltip('Go to my location'), findsOneWidget);
    expect(find.textContaining('USGS'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('layer picker remains functional when multiple layers exist', (
    tester,
  ) async {
    String? selected;
    Widget picker(List<String> styles) => MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          actions: [
            MapLayerPicker<String>(
              styles: styles,
              selected: 'topo',
              labelOf: (s) => s == 'topo' ? 'Topo' : 'Other',
              onSelected: (s) => selected = s,
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(picker(['topo']));
    expect(find.byTooltip('Map style'), findsNothing);

    await tester.pumpWidget(picker(['topo', 'other']));
    expect(find.byTooltip('Map style'), findsOneWidget);
    await tester.tap(find.byTooltip('Map style'));
    await tester.pumpAndSettle();
    expect(find.text('Topo'), findsOneWidget);
    final other = find.ancestor(
      of: find.text('Other'),
      matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
    );
    await tester.tap(other);
    await tester.pumpAndSettle();
    expect(selected, 'other');
  });
}
