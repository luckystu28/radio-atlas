import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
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
import 'package:radio_atlas/data/catalog/bundled_catalog.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/catalog/catalog_update_service.dart';
import 'package:radio_atlas/data/catalog/state_pack_downloader.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/query_filter.dart';
import 'package:radio_atlas/features/setup/first_launch_setup_page.dart';
import 'package:radio_atlas/features/shell/home_shell.dart';

import 'helpers/test_assets.dart';

class _MockCatalogServer {
  _MockCatalogServer._(this.server, this.requestedPaths, this.rangeHeaders);

  final HttpServer server;
  final List<String> requestedPaths;
  final List<String> rangeHeaders;

  String get origin => 'http://127.0.0.1:${server.port}/';
  String get manifestUrl => '${origin}manifest.json';

  Future<void> close() => server.close(force: true);

  static Future<_MockCatalogServer> start({
    required Map<String, List<int>> files,
    String version = '2026.12.31',
    bool perStateManifest = true,
    bool corruptFirstState = false,
  }) async {
    final requested = <String>[];
    final ranges = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${server.port}/';

    final archive = Archive();
    final catalogBytes = File('assets/catalog/catalog.json').readAsBytesSync();
    archive.addFile(
      ArchiveFile('catalog.json', catalogBytes.length, catalogBytes),
    );
    final usBytes = File('assets/catalog/US.bin').readAsBytesSync();
    archive.addFile(ArchiveFile('US.bin', usBytes.length, usBytes));
    for (final entry in files.entries) {
      archive.addFile(
        ArchiveFile('${entry.key}.bin', entry.value.length, entry.value),
      );
    }
    final zipBytes = ZipEncoder().encode(archive);
    final zipSha = sha256.convert(zipBytes).toString();

    final statesMap = <String, dynamic>{};
    for (final entry in files.entries) {
      final code = entry.key;
      final bytes = entry.value;
      statesMap[code] = {
        'file': 'state-$code.bin',
        'url': '${origin}state-$code.bin',
        'sha256': sha256.convert(bytes).toString(),
        'size': bytes.length,
        'version': version,
      };
    }

    final manifest = <String, dynamic>{
      'catalog_version': version,
      'version': version,
      'sha256': zipSha,
      'pack_url': '${origin}catalog-pack.zip',
      'pack_size': zipBytes.length,
      'published_at': '2026-12-31T01:25:07Z',
      if (perStateManifest) 'states': statesMap,
    };

    server.listen((HttpRequest req) async {
      final path = req.uri.path;
      requested.add(path);
      if (path == '/manifest.json') {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(manifest));
        await req.response.close();
        return;
      }

      List<int>? payload;
      if (path == '/catalog-pack.zip') {
        payload = zipBytes;
      } else if (path.startsWith('/state-') && path.endsWith('.bin')) {
        final code = path.substring('/state-'.length, path.length - 4);
        payload = files[code];
        if (payload != null && corruptFirstState) {
          payload = List<int>.from(payload)..[0] = (payload[0] ^ 0xFF);
        }
      }

      if (payload == null) {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }

      final range = req.headers.value('range');
      if (range != null && range.startsWith('bytes=')) {
        ranges.add(range);
        final start = int.parse(range.substring(6).split('-').first);
        final slice = payload.sublist(start);
        req.response
          ..statusCode = 206
          ..contentLength = slice.length
          ..headers.set(
            'content-range',
            'bytes $start-${payload.length - 1}/${payload.length}',
          )
          ..add(slice);
        await req.response.close();
        return;
      }

      req.response
        ..statusCode = 200
        ..contentLength = payload.length
        ..add(payload);
      await req.response.close();
    });

    return _MockCatalogServer._(server, requested, ranges);
  }
}

/// Pure-Dart MockClient for widget tests (no real sockets inside fakeAsync).
(http.Client, List<String>) _mockHttpClient({
  required Map<String, List<int>> files,
  Map<String, int>? overrideSizes,
  String version = '2026.12.31',
}) {
  const origin = CatalogUpdateService.defaultTrustedOrigin;
  final requested = <String>[];
  final statesMap = <String, dynamic>{};
  for (final e in files.entries) {
    statesMap[e.key] = {
      'file': 'state-${e.key}.bin',
      'url': '${origin}releases/download/catalog-latest/state-${e.key}.bin',
      'sha256': sha256.convert(e.value).toString(),
      'size': overrideSizes?[e.key] ?? e.value.length,
      'version': version,
    };
  }
  final manifest = {
    'catalog_version': version,
    'version': version,
    'sha256': sha256.convert(const [1, 2, 3]).toString(),
    'pack_url': '${origin}releases/download/catalog-latest/catalog-pack.zip',
    'states': statesMap,
  };

  final client = MockClient.streaming((request, bodyStream) async {
    final path = request.url.path;
    requested.add(path);
    if (path.endsWith('/manifest.json')) {
      final bytes = utf8.encode(jsonEncode(manifest));
      return http.StreamedResponse(
        Stream.value(bytes),
        200,
        contentLength: bytes.length,
        request: request,
      );
    }
    for (final e in files.entries) {
      if (path.endsWith('/state-${e.key}.bin')) {
        return http.StreamedResponse(
          Stream.value(e.value),
          200,
          contentLength: e.value.length,
          request: request,
        );
      }
    }
    return http.StreamedResponse(const Stream.empty(), 404, request: request);
  });
  return (client, requested);
}

Future<AppController> _freshSetupController({
  required http.Client client,
  required Directory root,
  required AppDatabase db,
  FakeConnectivityProbe? probe,
  bool strictOffline = false,
}) async {
  final index = loadIndex();
  final gate = NetworkGate(strictOffline: strictOffline);
  final downloader = StatePackDownloader(
    rootDir: root,
    networkGate: gate,
    httpClient: client,
  );
  await CatalogSeeder.seedNationwideOnly(db, index, loadStateFile);
  final services = await AppServices.fromParts(
    db: db,
    root: root,
    index: index,
    loadState: (code) async {
      if (code.toUpperCase() == nationwideState) return loadStateFile('US');
      final cached = await downloader.readCachedState(code);
      if (cached != null) return cached;
      final map = await downloader.downloadStates([code], index: index);
      return map[code.toUpperCase()]!.readAsBytes();
    },
    networkGate: gate,
    connectivityProbe:
        probe ?? FakeConnectivityProbe(NetworkStatus.wifiUnmetered),
    downloader: downloader,
    usePlaceholderTiles: true,
  );
  final c = AppController(services);
  await c.init();
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    HttpOverrides.global = null;
    AppController.debugPersistenceInTests = true;
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    AppController.debugPersistenceInTests = false;
  });

  test(
    'pubspec bundles only catalog.json and US.bin, not per-state .bin files',
    () {
      final pubspec = readAsset('pubspec.yaml');
      expect(pubspec, contains('assets/catalog/catalog.json'));
      expect(pubspec, contains('assets/catalog/US.bin'));
      expect(pubspec, isNot(contains('- assets/catalog/\n')));
    },
  );

  test('CatalogDownloadPolicy threshold and background gating rules', () {
    const under = CatalogDownloadPolicy.meteredWarningThresholdBytes - 1;
    const at = CatalogDownloadPolicy.meteredWarningThresholdBytes;

    expect(
      CatalogDownloadPolicy.needsMeteredWarning(
        downloadBytes: under,
        status: NetworkStatus.mobile,
      ),
      isFalse,
    );
    expect(
      CatalogDownloadPolicy.needsMeteredWarning(
        downloadBytes: at,
        status: NetworkStatus.mobile,
      ),
      isTrue,
    );
    expect(
      CatalogDownloadPolicy.needsMeteredWarning(
        downloadBytes: at,
        status: NetworkStatus.wifiMetered,
      ),
      isTrue,
    );
    expect(
      CatalogDownloadPolicy.needsMeteredWarning(
        downloadBytes: at,
        status: NetworkStatus.wifiUnmetered,
      ),
      isFalse,
    );

    expect(
      CatalogDownloadPolicy.allowsBackgroundDownload(
        mode: CatalogAutoUpdateMode.wifiOnly,
        status: NetworkStatus.mobile,
        strictOffline: false,
      ),
      isFalse,
    );
    expect(
      CatalogDownloadPolicy.allowsBackgroundDownload(
        mode: CatalogAutoUpdateMode.wifiOnly,
        status: NetworkStatus.wifiUnmetered,
        strictOffline: false,
      ),
      isTrue,
    );
    expect(
      CatalogDownloadPolicy.allowsBackgroundDownload(
        mode: CatalogAutoUpdateMode.wifiAndMobile,
        status: NetworkStatus.mobile,
        strictOffline: false,
      ),
      isTrue,
    );
    expect(
      CatalogDownloadPolicy.allowsBackgroundDownload(
        mode: CatalogAutoUpdateMode.off,
        status: NetworkStatus.wifiUnmetered,
        strictOffline: false,
      ),
      isFalse,
    );
    expect(
      CatalogDownloadPolicy.allowsBackgroundDownload(
        mode: CatalogAutoUpdateMode.wifiAndMobile,
        status: NetworkStatus.wifiUnmetered,
        strictOffline: true,
      ),
      isFalse,
    );
  });

  test('StatePackDownloader resumes via HTTP Range, rejects bad SHA-256, and validates redirects', () async {
    final root = Directory.systemTemp.createTempSync('ra_dl_resume');
    addTearDown(() => root.deleteSync(recursive: true));
    final deBytes = await loadStateFile('DE');

    // 1. Pre-seed partial .part file (simulating interrupted download) and verify Range resume.
    final server = await _MockCatalogServer.start(files: {'DE': deBytes});
    addTearDown(server.close);

    final dl = StatePackDownloader(
      rootDir: root,
      networkGate: NetworkGate(),
      manifestUrl: server.manifestUrl,
      trustedPackOrigins: [server.origin],
    );
    dl.stagingDir.createSync(recursive: true);
    final half = deBytes.length ~/ 2;
    final partFile = File('${dl.stagingDir.path}/state-DE.bin.part');
    partFile.writeAsBytesSync(deBytes.sublist(0, half));

    final files = await dl.downloadStates(['DE']);
    expect(server.rangeHeaders, ['bytes=$half-']);
    expect(files['DE']!.readAsBytesSync(), equals(deBytes));
    expect(partFile.existsSync(), isFalse);

    // 2. Checksum failure deletes staging file and throws CatalogIntegrityException.
    final badServer = await _MockCatalogServer.start(
      files: {'DE': deBytes},
      corruptFirstState: true,
    );
    addTearDown(badServer.close);
    final badDl = StatePackDownloader(
      rootDir: root,
      networkGate: NetworkGate(),
      manifestUrl: badServer.manifestUrl,
      trustedPackOrigins: [badServer.origin],
    );
    await expectLater(
      badDl.downloadStates(['DE']),
      throwsA(isA<CatalogIntegrityException>()),
    );
    expect(
      File('${badDl.stagingDir.path}/state-DE.bin.part').existsSync(),
      isFalse,
    );

    // 3. Redirect host allowlist.
    final prodDl = StatePackDownloader(
      rootDir: root,
      networkGate: NetworkGate(),
    );
    expect(
      prodDl.isTrustedRedirectUrl(
        'https://objects.githubusercontent.com/github-production-release-asset/state-DE.bin',
      ),
      isTrue,
    );
    expect(
      prodDl.isTrustedRedirectUrl('https://evil.example.com/state-DE.bin'),
      isFalse,
    );
    expect(
      prodDl.isTrustedRedirectUrl(
        'http://objects.githubusercontent.com/state-DE.bin',
      ),
      isFalse,
    );
  });

  test(
    'StatePackDownloader falls back gracefully to legacy catalog-pack.zip',
    () async {
      final root = Directory.systemTemp.createTempSync('ra_dl_legacy');
      addTearDown(() => root.deleteSync(recursive: true));
      final deBytes = await loadStateFile('DE');
      final server = await _MockCatalogServer.start(
        files: {'DE': deBytes},
        perStateManifest: false,
      );
      addTearDown(server.close);

      final dl = StatePackDownloader(
        rootDir: root,
        networkGate: NetworkGate(),
        manifestUrl: server.manifestUrl,
        trustedPackOrigins: [server.origin],
      );
      final manifest = await dl.fetchManifest();
      expect(manifest.hasPerStatePacks, isFalse);
      final files = await dl.downloadStates(['DE'], manifest: manifest);
      expect(files['DE']!.readAsBytesSync(), equals(deBytes));
      expect(server.requestedPaths, contains('/catalog-pack.zip'));
    },
  );

  test('CatalogUpdateService updates ONLY selected states and respects autoUpdateMode + Strict Offline', () async {
    final root = Directory.systemTemp.createTempSync('ra_upd_sel');
    addTearDown(() => root.deleteSync(recursive: true));
    final deBytes = await loadStateFile('DE');
    final mdBytes = await loadStateFile('MD');
    final server = await _MockCatalogServer.start(
      files: {'DE': deBytes, 'MD': mdBytes},
      version: '2026.12.31',
    );
    addTearDown(server.close);

    final dbPath = '${root.path}/atlas.sqlite';
    final db = AppDatabase.openFile(dbPath);
    addTearDown(db.close);
    final index = loadIndex();
    await CatalogSeeder.seed(
      db,
      index,
      loadStateFile,
      onlyStates: const ['DE'],
    );
    expect(db.loadedStates(), ['DE']);

    final mobileProbe = FakeConnectivityProbe(NetworkStatus.mobile);
    final svcSkipped = CatalogUpdateService(
      db: db,
      networkGate: NetworkGate(),
      rootDir: root,
      index: index,
      manifestUrl: server.manifestUrl,
      trustedPackOrigins: [server.origin],
      connectivityProbe: mobileProbe,
      autoUpdateMode: CatalogAutoUpdateMode.wifiOnly,
    );
    final skippedRes = await svcSkipped.checkInBackground();
    expect(skippedRes.outcome, CatalogUpdateOutcome.skipped);
    expect(server.requestedPaths, isEmpty);

    final svcOffline = CatalogUpdateService(
      db: db,
      networkGate: NetworkGate(strictOffline: true),
      rootDir: root,
      index: index,
      manifestUrl: server.manifestUrl,
      trustedPackOrigins: [server.origin],
      connectivityProbe: FakeConnectivityProbe(NetworkStatus.wifiUnmetered),
    );
    final blockedRes = await svcOffline.checkAndApply(manual: true);
    expect(blockedRes.outcome, CatalogUpdateOutcome.blockedOffline);
    expect(server.requestedPaths, isEmpty);

    AppDatabase liveDb = db;
    final svcWifi = CatalogUpdateService(
      db: liveDb,
      networkGate: NetworkGate(),
      rootDir: root,
      index: index,
      manifestUrl: server.manifestUrl,
      trustedPackOrigins: [server.origin],
      connectivityProbe: FakeConnectivityProbe(NetworkStatus.wifiUnmetered),
      autoUpdateMode: CatalogAutoUpdateMode.wifiOnly,
      onDbReopened: (path) => liveDb = AppDatabase.openFile(path),
    );
    final updatedRes = await svcWifi.checkInBackground();
    expect(updatedRes.outcome, CatalogUpdateOutcome.updated);
    expect(updatedRes.updatedStates, ['DE']);
    expect(server.requestedPaths, contains('/state-DE.bin'));
    expect(server.requestedPaths, isNot(contains('/state-MD.bin')));
    expect(liveDb.getMeta(CatalogSeeder.versionKey), '2026.12.31');
    expect(liveDb.loadedStates(), ['DE']);
  });

  test('Upgrade path keeps existing data, infers loaded states, and skips first-launch picker', () async {
    final root = Directory.systemTemp.createTempSync('ra_upgrade');
    addTearDown(() => root.deleteSync(recursive: true));
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final index = loadIndex();
    await CatalogSeeder.seed(
      db,
      index,
      loadStateFile,
      onlyStates: const ['DE', 'MD'],
    );
    db.raw.execute(
      "DELETE FROM meta WHERE key IN ('loaded_states', 'setup_complete')",
    );

    final services = await AppServices.fromParts(
      db: db,
      root: root,
      index: index,
      loadState: loadStateFile,
      usePlaceholderTiles: true,
    );
    expect(services.needsFirstLaunchSetup, isFalse);
    expect(db.loadedStates(), ['DE', 'MD']);
    expect(db.frequencyCount(), greaterThan(0));
  });

  test(
    'Auto-update setting defaults to Wi-Fi only and persists across restarts',
    () async {
      final root = Directory.systemTemp.createTempSync('ra_pref');
      addTearDown(() => root.deleteSync(recursive: true));
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final services = await realServices(db, root, states: const ['DE']);

      final c1 = AppController(services);
      await c1.init();
      expect(c1.autoUpdateMode, CatalogAutoUpdateMode.wifiOnly);

      await c1.setAutoUpdateMode(CatalogAutoUpdateMode.wifiAndMobile);
      expect(c1.autoUpdateMode, CatalogAutoUpdateMode.wifiAndMobile);

      final c2 = AppController(services);
      await c2.init();
      expect(c2.autoUpdateMode, CatalogAutoUpdateMode.wifiAndMobile);
    },
  );

  test(
    'Add and remove state preserves favorites and cleans active filter',
    () async {
      final root = Directory.systemTemp.createTempSync('ra_add_rm');
      addTearDown(() => root.deleteSync(recursive: true));
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final services = await realServices(db, root, states: const ['DE']);
      final c = AppController(services);
      await c.init();
      expect(c.loadedStates, {'DE'});

      await c.installPack('state-MD');
      expect(c.loadedStates, {'DE', 'MD'});

      final mdRow = db
          .query(
            const FrequencyQuery(
              stateCode: 'MD',
              includeNationwide: false,
              limit: 1,
            ),
          )
          .items
          .first;
      db.setFavorite(mdRow.id!, true);
      c.setRegions(stateCodes: {'MD'}, countyFips: {});
      expect(c.filter.stateCodes, ['MD']);

      await c.deletePack('state-MD', preserveFavorites: true);
      expect(c.loadedStates, {'DE'});
      expect(c.filter.stateCodes, isEmpty);
      expect(db.favoriteCountInState('MD'), 1);
    },
  );

  testWidgets(
    'First-launch picker downloads selected state, handles offline+retry, and metered Confirm/Cancel',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.reset);

      final root = Directory.systemTemp.createTempSync('ra_first_launch');
      addTearDown(() => root.deleteSync(recursive: true));
      final deBytes = await loadStateFile('DE');
      final (client, requested) = _mockHttpClient(
        files: {'DE': deBytes},
        overrideSizes: {'DE': 3 * 1024 * 1024},
      );

      final db = AppDatabase.memory();
      addTearDown(db.close);
      final probe = FakeConnectivityProbe(NetworkStatus.offline);
      final c = await _freshSetupController(
        client: client,
        root: root,
        db: db,
        probe: probe,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('setup-offline-card')), findsOneWidget);
      expect(find.text('Needs internet for first setup'), findsOneWidget);

      probe.status = NetworkStatus.mobile;
      await tester.tap(find.byKey(const ValueKey('setup-offline-retry')));
      await tester.pumpAndSettle();
      expect(find.byType(FirstLaunchSetupPage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('setup-auto-update-mode')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('setup-state-search')),
        'Delaware',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('setup-state-DE')));
      await tester.pumpAndSettle();

      // Metered warning -> Cancel makes 0 state pack downloads.
      await tester.tap(find.byKey(const ValueKey('setup-continue')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('metered-download-dialog')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('metered-cancel')));
      await tester.pumpAndSettle();
      expect(requested.where((p) => p.contains('state-')), isEmpty);
      expect(c.services.needsFirstLaunchSetup, isTrue);

      // Metered warning -> Confirm downloads DE and enters HomeShell.
      await tester.tap(find.byKey(const ValueKey('setup-continue')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('metered-confirm')));
      await tester.pump();
      await tester.runAsync(() async {
        for (var i = 0; i < 40 && c.services.needsFirstLaunchSetup; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      });
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(c.services.needsFirstLaunchSetup, isFalse);
      expect(c.loadedStates, {'DE'});
      expect(find.byType(HomeShell), findsOneWidget);
      expect(requested.any((p) => p.endsWith('state-DE.bin')), isTrue);
    },
  );

  testWidgets(
    'First-launch metered warning Defer to Wi-Fi queues state and enters app',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.reset);

      final root = Directory.systemTemp.createTempSync('ra_defer');
      addTearDown(() => root.deleteSync(recursive: true));
      final deBytes = await loadStateFile('DE');
      final (client, requested) = _mockHttpClient(
        files: {'DE': deBytes},
        overrideSizes: {'DE': 3 * 1024 * 1024},
      );

      final db = AppDatabase.memory();
      addTearDown(db.close);
      final c = await _freshSetupController(
        client: client,
        root: root,
        db: db,
        probe: FakeConnectivityProbe(NetworkStatus.mobile),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('setup-state-search')),
        'Delaware',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('setup-state-DE')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('setup-continue')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('metered-defer')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(c.deferredStates, {'DE'});
      expect(c.services.needsFirstLaunchSetup, isFalse);
      expect(requested.where((p) => p.contains('state-')), isEmpty);
    },
  );

  testWidgets(
    'First-launch picker has no overflow at 320px and 360px @ 1.3x text scale',
    (tester) async {
      for (final width in [320.0, 360.0]) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 680);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;

        final root = Directory.systemTemp.createTempSync(
          'ra_layout_${width.toInt()}',
        );
        final deBytes = await loadStateFile('DE');
        final (client, _) = _mockHttpClient(files: {'DE': deBytes});
        final db = AppDatabase.memory();
        final c = await _freshSetupController(
          client: client,
          root: root,
          db: db,
          probe: FakeConnectivityProbe(NetworkStatus.wifiUnmetered),
        );

        await tester.pumpWidget(
          ChangeNotifierProvider.value(value: c, child: const RadioAtlasApp()),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FirstLaunchSetupPage), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'width=$width');

        db.close();
        root.deleteSync(recursive: true);
      }
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    },
  );
}
