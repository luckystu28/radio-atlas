import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/app_services.dart';
import 'package:radio_atlas/core/network/connectivity_probe.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/catalog/catalog_update_service.dart';
import 'package:radio_atlas/data/catalog/state_pack_downloader.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/features/detail/frequency_detail_sheet.dart';
import 'package:radio_atlas/features/explore/explore_page.dart';
import 'package:radio_atlas/features/legal/terms.dart';
import 'package:radio_atlas/features/settings/settings_page.dart';

import 'helpers/test_assets.dart';

/// Run with: RADIO_ATLAS_SHOTS=/path/to/output flutter test test/catalog_screenshots_test.dart
final String? outDir = Platform.environment['RADIO_ATLAS_SHOTS'];
const double dpr = 2.625;

String flutterRoot() {
  final fromEnv = Platform.environment['FLUTTER_ROOT'];
  if (fromEnv != null &&
      Directory('$fromEnv/bin/cache/artifacts/material_fonts').existsSync()) {
    return fromEnv;
  }
  var dir = File(Platform.resolvedExecutable).parent;
  while (!Directory('${dir.path}/bin/cache/artifacts/material_fonts')
      .existsSync()) {
    if (dir.parent.path == dir.path) {
      throw StateError('Flutter SDK fonts not found; set FLUTTER_ROOT.');
    }
    dir = dir.parent;
  }
  return dir.path;
}

Future<void> loadFont(String family, List<File> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await loader.load();
}

Future<void> loadFonts() async {
  final material = Directory(
    '${flutterRoot()}/bin/cache/artifacts/material_fonts',
  );
  final roboto = material
      .listSync()
      .whereType<File>()
      .where(
        (f) =>
            f.uri.pathSegments.last.startsWith('Roboto-') &&
            f.path.endsWith('.ttf'),
      )
      .toList();
  await loadFont('Inter', [File('assets/fonts/Inter.ttf')]);
  await loadFont('JetBrainsMono', [File('assets/fonts/JetBrainsMono.ttf')]);
  await loadFont('Roboto', roboto);
  final icons = File('${material.path}/MaterialIcons-Regular.otf');
  await loadFont('MaterialIcons', [icons]);
  await loadFont('packages/material_ui/MaterialIcons', [icons]);
}

Future<void> settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> snap(WidgetTester tester, String name) async {
  final context = tester.element(find.byType(RadioAtlasApp));
  await tester.runAsync(() async {
    await precacheImage(
      const AssetImage('assets/logo/radio_atlas_logo.png'),
      context,
    );
  });
  await settle(tester, 3);
  expect(tester.takeException(), isNull, reason: name);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('screenshot')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: dpr);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(outDir!).createSync(recursive: true);
    File('$outDir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

void phone(WidgetTester tester) {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = const Size(412, 915) * dpr;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  });
}

Future<void> pumpApp(WidgetTester tester, AppController c) async {
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('screenshot'),
      child: ChangeNotifierProvider.value(
        value: c,
        child: const RadioAtlasApp(),
      ),
    ),
  );
  await settle(tester);
}

Future<AppController> freshController(NetworkStatus status) async {
  final root = Directory.systemTemp.createTempSync('ra_catalog_shots_');
  final db = AppDatabase.memory();
  addTearDown(() {
    db.close();
    root.deleteSync(recursive: true);
  });
  final index = loadIndex();
  await CatalogSeeder.seedNationwideOnly(db, index, loadStateFile);
  final states = <String, dynamic>{};
  for (final s in index.states) {
    states[s.code] = {
      'file': 'state-${s.code}.bin',
      'url':
          '${CatalogUpdateService.defaultTrustedOrigin}releases/download/catalog-latest/state-${s.code}.bin',
      'sha256': '0' * 64,
      'size': File('assets/catalog/${s.code}.bin').lengthSync(),
      'count': s.recordCount,
      'version': index.version,
    };
  }
  final gate = NetworkGate();
  final client = MockClient((request) async {
    if (request.url.path.endsWith('/manifest.json')) {
      return http.Response(
        jsonEncode({
          'catalog_version': index.version,
          'version': index.version,
          'states': states,
        }),
        200,
      );
    }
    return http.Response('not used', 404);
  });
  final services = await AppServices.fromParts(
    db: db,
    root: root,
    index: index,
    loadState: loadStateFile,
    networkGate: gate,
    connectivityProbe: FakeConnectivityProbe(status),
    downloader: StatePackDownloader(
      rootDir: root,
      networkGate: gate,
      httpClient: client,
    ),
    usePlaceholderTiles: true,
  );
  final c = AppController(services);
  await c.init();
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (outDir == null) {
    test(
      'catalog screenshots',
      () {},
      skip: 'Set RADIO_ATLAS_SHOTS to render screenshots.',
    );
    return;
  }

  setUpAll(loadFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('first-launch picker', (tester) async {
    phone(tester);
    final c = await freshController(NetworkStatus.wifiUnmetered);
    await pumpApp(tester, c);
    await tester.tap(find.byKey(const ValueKey('setup-state-AL')));
    await tester.tap(find.byKey(const ValueKey('setup-state-AK')));
    await settle(tester);
    await snap(tester, '07_first_launch_picker');
  });

  testWidgets('first-launch offline', (tester) async {
    phone(tester);
    final c = await freshController(NetworkStatus.offline);
    await pumpApp(tester, c);
    expect(find.text('Needs internet for first setup'), findsOneWidget);
    await snap(tester, '08_first_launch_offline');
  });

  testWidgets('metered warning', (tester) async {
    phone(tester);
    final c = await freshController(NetworkStatus.mobile);
    await pumpApp(tester, c);
    await tester.tap(find.byKey(const ValueKey('setup-all-us')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('setup-continue')));
    await settle(tester);
    expect(
      find.byKey(const ValueKey('metered-download-dialog')),
      findsOneWidget,
    );
    await snap(tester, '10_metered_warning');
  });

  testWidgets('main screens', (tester) async {
    phone(tester);
    final root = Directory.systemTemp.createTempSync('ra_main_shots_');
    final db = AppDatabase.memory();
    addTearDown(() {
      db.close();
      root.deleteSync(recursive: true);
    });
    final services = await realServices(db, root, states: const ['DE']);
    AppController.debugPersistenceInTests = true;
    addTearDown(() => AppController.debugPersistenceInTests = false);
    final c = AppController(services);
    await c.init();
    await c.setTheme(AtlasThemeSpec.all.firstWhere((s) => s.hasBoth).id);
    await pumpApp(tester, c);
    await snap(tester, '02_explore_spacing');

    await tester.tap(
      find.byKey(const ValueKey('filters-button')).hitTestable(),
    );
    await settle(tester);
    expect(find.byKey(const ValueKey('filters-sheet')), findsOneWidget);
    await snap(tester, '03_filters_headings');
    Navigator.of(tester.element(find.byType(ExplorePage))).pop();
    await settle(tester);

    unawaited(
      showFrequencyDetail(
        tester.element(find.byType(ExplorePage)),
        c.page.first,
      ),
    );
    await settle(tester);
    await snap(tester, '04_detail_spacing');
    Navigator.of(tester.element(find.byType(ExplorePage))).pop();
    await settle(tester);

    await tester.tap(find.text('Offline').last);
    await settle(tester);
    await snap(tester, '05_offline_packs');

    await tester.tap(find.text('Settings').last);
    await settle(tester);
    final settingsScroll = find
        .descendant(
          of: find.byType(SettingsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    ScrollPosition getPosition() =>
        tester.state<ScrollableState>(settingsScroll).position;
    final remember = find.byKey(const ValueKey('remember-last-view'));
    while (remember.evaluate().isEmpty) {
      getPosition().jumpTo(
        (getPosition().pixels + 200).clamp(0.0, getPosition().maxScrollExtent),
      );
      await settle(tester, 2);
    }
    final note = find.textContaining('has dark and light versions.');
    getPosition().jumpTo(
      (getPosition().pixels + tester.getTopLeft(note).dy - 220).clamp(
        0.0,
        getPosition().maxScrollExtent,
      ),
    );
    await settle(tester);
    c.lastCatalogUpdate = null;
    await c.setBrightnessPreference(c.brightnessPreference);
    await snap(tester, '06_settings_spacing_and_updates');

    final check = find.byKey(const ValueKey('check-catalog-updates'));
    while (check.evaluate().isEmpty) {
      getPosition().jumpTo(
        (getPosition().pixels + 200).clamp(0.0, getPosition().maxScrollExtent),
      );
      await settle(tester, 2);
    }
    final label = find.text('Automatic catalog updates');
    getPosition().jumpTo(
      (getPosition().pixels + tester.getTopLeft(label).dy - 300).clamp(
        0.0,
        getPosition().maxScrollExtent,
      ),
    );
    await settle(tester);
    await snap(tester, '09_settings_auto_updates');
  });

  testWidgets('before you start notice', (tester) async {
    Terms.debugBypassInTests = false;
    addTearDown(() => Terms.debugBypassInTests = true);
    phone(tester);
    final c = await freshController(NetworkStatus.wifiUnmetered);
    await pumpApp(tester, c);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settle(tester);
    expect(find.text('Before you start'), findsOneWidget);
    await snap(tester, '11_before_you_start');
  });

  testWidgets('settings about terms and map without layer picker', (tester) async {
    phone(tester);
    final root = Directory.systemTemp.createTempSync('ra_legal_shots_');
    final db = AppDatabase.memory();
    addTearDown(() {
      db.close();
      root.deleteSync(recursive: true);
    });
    final services = await realServices(db, root, states: const ['DE']);
    final c = AppController(services);
    await c.init();
    await pumpApp(tester, c);

    await tester.tap(find.text('Settings').last);
    await settle(tester);
    final settingsScroll = find
        .descendant(
          of: find.byType(SettingsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    Future<void> showAtTop(Finder target, double top) async {
      ScrollPosition current() =>
          tester.state<ScrollableState>(settingsScroll).position;
      var guard = 0;
      while (target.evaluate().isEmpty && guard++ < 200) {
        final position = current();
        position.jumpTo(
          (position.pixels + 200).clamp(0.0, position.maxScrollExtent),
        );
        await settle(tester, 2);
      }
      expect(target, findsOneWidget);
      final position = current();
      position.jumpTo(
        (position.pixels + tester.getTopLeft(target).dy - top).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
      await settle(tester);
    }

    await showAtTop(find.text('FCC licence database (ULS)'), 150);
    await snap(tester, '16_settings_data_sources');
    await showAtTop(find.text('CISA'), 110);
    await snap(tester, '17_settings_data_sources_continued');

    final terms = find.byKey(const ValueKey('settings-terms'));
    await showAtTop(find.byKey(const ValueKey('settings-app-version')), 150);
    expect(find.text('Version 1.4.2'), findsOneWidget);
    await snap(tester, '12_settings_about');

    await tester.ensureVisible(terms);
    await settle(tester);
    expect(terms.hitTestable(), findsOneWidget);
    await tester.tap(terms);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settle(tester);
    expect(find.byType(TermsPage), findsOneWidget);
    expect(
      find.textContaining('1. Who we are.', findRichText: true),
      findsOneWidget,
    );
    await snap(tester, '13_settings_about_terms');

    Navigator.of(tester.element(find.byType(TermsPage))).pop();
    await settle(tester);
    await tester.tap(find.text('Map').last);
    await settle(tester);
    expect(find.byTooltip('Map style'), findsNothing);
    expect(find.byTooltip('Go to my location'), findsOneWidget);
    await snap(tester, '15_map_no_layer_picker');
  });
}
