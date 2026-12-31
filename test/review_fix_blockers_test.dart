import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/core/rf/receiver_profile.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/catalog/catalog_update_service.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';
import 'package:radio_atlas/data/models/query_filter.dart';

import 'helpers/test_assets.dart';

import 'package:radio_atlas/widgets/filter_bar.dart';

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
    AppTheme.apply(AtlasThemeSpec.sunset.dark!);
  });

  group('CatalogUpdateService security', () {
    test('safeRelativePath rejects traversal', () {
      expect(
        () => CatalogUpdateService.safeRelativePath('../escaped.txt'),
        throwsStateError,
      );
      expect(
        () => CatalogUpdateService.safeRelativePath(r'..\escaped.txt'),
        throwsStateError,
      );
      expect(
        () => CatalogUpdateService.safeRelativePath('/tmp/escaped.txt'),
        throwsStateError,
      );
      expect(
        CatalogUpdateService.safeRelativePath('catalog.json'),
        'catalog.json',
      );
    });

    test('missing sha256 rejected', () async {
      final result = await _runManifest({
        'catalog_version': '2026.12.30',
        'pack_url': 'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/catalog-pack.zip',
      });
      expect(result.outcome, CatalogUpdateOutcome.failedSilently);
      expect(result.message, contains('sha256'));
    });

    test('invalid non-64-hex sha256 rejected', () async {
      final result = await _runManifest({
        'catalog_version': '2026.12.30',
        'pack_url': 'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/catalog-pack.zip',
        'sha256': 'deadbeef',
      });
      expect(result.outcome, CatalogUpdateOutcome.failedSilently);
      expect(result.message, contains('sha256'));
    });

    test('http pack_url rejected', () async {
      final result = await _runManifest({
        'catalog_version': '2026.12.30',
        'pack_url': 'http://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/catalog-pack.zip',
        'sha256':
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      });
      expect(result.outcome, CatalogUpdateOutcome.failedSilently);
      expect(result.message, contains('Untrusted'));
    });

    test('untrusted host pack_url rejected', () async {
      final result = await _runManifest({
        'catalog_version': '2026.12.30',
        'pack_url': 'https://evil.example/catalog-pack.zip',
        'sha256':
            'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      });
      expect(result.outcome, CatalogUpdateOutcome.failedSilently);
      expect(result.message, contains('Untrusted'));
    });

    test('inline files path traversal rejected', () async {
      final root = Directory.systemTemp.createTempSync('ra_trav');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final outside = File(
        pjoin(root.parent.path, 'escaped-should-not-exist.txt'),
      );
      addTearDown(() {
        if (outside.existsSync()) outside.deleteSync();
      });
      final db = AppDatabase.memory()
        ..setMeta(CatalogSeeder.versionKey, '2026.12.20');
      addTearDown(db.close);
      final packBytes = utf8.encode('pack-bytes');
      final digest = sha256.convert(packBytes).toString();
      final client = MockClient((request) async {
        if (request.url.toString().contains('manifest.json')) {
          return http.Response(
            jsonEncode({
              'catalog_version': '2026.12.30',
              'pack_url': 'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/catalog-pack.zip',
              'sha256': digest,
              'files': {
                '../escaped.txt': 'hacked',
                'catalog.json': '{"version":"2026.12.30","services":[],"sources":[],"states":[]}',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response.bytes(Uint8List.fromList(packBytes), 200);
      });
      final result = await CatalogUpdateService(
        db: db,
        networkGate: NetworkGate(),
        rootDir: root,
        httpClient: client,
      ).checkAndApply();
      expect(result.outcome, CatalogUpdateOutcome.failedSilently);
      expect(outside.existsSync(), isFalse);
    });
  });

  group('Catalog apply safety and versioning', () {
    test('shouldReseedFromBundled never reverts newer catalogs', () {
      expect(
        CatalogUpdateService.shouldReseedFromBundled(null, '2026.12.29'),
        isTrue,
      );
      expect(
        CatalogUpdateService.shouldReseedFromBundled('', '2026.12.29'),
        isTrue,
      );
      expect(
        CatalogUpdateService.shouldReseedFromBundled(
          '2026.12.20',
          '2026.12.29',
        ),
        isTrue,
      );
      expect(
        CatalogUpdateService.shouldReseedFromBundled(
          '2026.12.29',
          '2026.12.29',
        ),
        isFalse,
      );
      expect(
        CatalogUpdateService.shouldReseedFromBundled(
          '2026.12.31',
          '2026.12.29',
        ),
        isFalse,
      );
    });

    test('DB at 2026.12.31 is not reverted by bundled 2026.12.29', () async {
      final root = Directory.systemTemp.createTempSync('ra_norevert');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final dbPath = pjoin(root.path, 'radio_atlas.sqlite');
      var db = AppDatabase.openFile(dbPath);
      await CatalogSeeder.seed(
        db,
        loadIndex(),
        loadStateFile,
        onlyStates: ['DE'],
      );
      db.setMeta(CatalogSeeder.versionKey, '2026.12.31');
      final countBefore = db.frequencyCount();
      db.close();
      db = AppDatabase.openFile(dbPath);
      final index = loadIndex();
      expect(index.version, '2026.12.29');
      expect(
        CatalogUpdateService.shouldReseedFromBundled(
          db.getMeta(CatalogSeeder.versionKey),
          index.version,
        ),
        isFalse,
      );
      expect(db.getMeta(CatalogSeeder.versionKey), '2026.12.31');
      expect(db.frequencyCount(), countBefore);
      expect(db.getMeta('bulk_loading'), anyOf(isNull, '0'));
      db.close();
    });

    test('failed mid-apply keeps live file DB intact', () async {
      final root = Directory.systemTemp.createTempSync('ra_atomic');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final dbPath = pjoin(root.path, 'radio_atlas.sqlite');
      AppDatabase? live = AppDatabase.openFile(dbPath);
      await CatalogSeeder.seed(
        live,
        loadIndex(),
        loadStateFile,
        onlyStates: ['DE'],
      );
      final before = live.frequencyCount();
      final sample = live.query(const FrequencyQuery(limit: 1)).items.single;
      live.setFavorite(sample.id!, true);
      live.insertFrequencies([
        FrequencyRecord(
          frequencyHz: 146520000,
          mode: 'FM',
          serviceType: 'Amateur/Ham',
          stateCode: 'DE',
          countyName: 'Kent County',
          countyFips: '10001',
          callsign: 'IMPORT1',
          source: 'import',
          packId: 'import-csv',
        ),
      ]);
      final favBefore = live.count(const FrequencyQuery(favoritesOnly: true));
      final importBefore = live
          .query(const FrequencyQuery(text: 'IMPORT1', limit: 5))
          .total;
      live.setMeta(CatalogSeeder.versionKey, '2026.12.20');
      final packBytes = utf8.encode('not-a-real-zip');
      final digest = sha256.convert(packBytes).toString();
      final client = MockClient((request) async {
        if (request.url.toString().contains('manifest.json')) {
          return http.Response(
            jsonEncode({
              'catalog_version': '2026.12.31',
              'pack_url': 'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/catalog-pack.zip',
              'sha256': digest,
              'files': {
                'catalog.json': '{"version":"2026.12.31","services":[],"sources":[],"states":[]}',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response.bytes(Uint8List.fromList(packBytes), 200);
      });
      final result = await CatalogUpdateService(
        db: live,
        networkGate: NetworkGate(),
        rootDir: root,
        httpClient: client,
        onDbReopened: (path) {
          live = AppDatabase.openFile(path);
          return live!;
        },
      ).checkAndApply();
      expect(result.outcome, CatalogUpdateOutcome.failedSilently);
      final db = live ?? AppDatabase.openFile(dbPath);
      live = db;
      expect(db.getMeta('bulk_loading'), anyOf(isNull, '0'));
      expect(db.frequencyCount(), greaterThanOrEqualTo(before));
      expect(db.count(const FrequencyQuery(favoritesOnly: true)), favBefore);
      expect(
        db.query(const FrequencyQuery(text: 'IMPORT1', limit: 5)).total,
        importBefore,
      );
      expect(db.query(const FrequencyQuery(limit: 1)).items, isNotEmpty);
      db.close();
    });
    test('WAL file-backed update keeps 3 favorites + CUSTOM1 import', () async {
      final root = Directory.systemTemp.createTempSync('ra_wal_fav');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final dbPath = pjoin(root.path, 'radio_atlas.sqlite');
      AppDatabase? live = AppDatabase.openFile(dbPath);
      expect(live.journalMode()?.toLowerCase(), 'wal');

      // Seed real catalog rows, then mark local version older so an update applies.
      await CatalogSeeder.seed(
        live,
        loadIndex(),
        loadStateFile,
        onlyStates: ['DE'],
      );
      live.setMeta(CatalogSeeder.versionKey, '2026.12.20');

      final samples = live.query(const FrequencyQuery(limit: 10)).items;
      expect(samples.length, greaterThanOrEqualTo(3));
      for (var i = 0; i < 3; i++) {
        live.setFavorite(samples[i].id!, true);
      }
      live.insertFrequencies([
        FrequencyRecord(
          frequencyHz: 462562500,
          mode: 'FM',
          serviceType: 'GMRS/FRS',
          stateCode: 'DE',
          countyName: 'Kent County',
          countyFips: '10001',
          callsign: 'CUSTOM1',
          source: 'import',
          packId: 'import-csv',
        ),
      ]);

      // Leave recent writes in the WAL (do not checkpoint/close).
      expect(File('$dbPath-wal').existsSync(), isTrue);
      expect(live.count(const FrequencyQuery(favoritesOnly: true)), 3);
      expect(
        live.query(const FrequencyQuery(text: 'CUSTOM1', limit: 5)).total,
        1,
      );

      // Pack ships only DE+US so CatalogSeeder does not seek missing state bins.
      final full = jsonDecode(
        File('assets/catalog/catalog.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final states = (full['states'] as List)
          .where((s) => (s as Map)['code'] == 'DE')
          .toList();
      final bumped = <String, dynamic>{
        ...full,
        'version': '2026.12.31',
        'states': states,
        'totals': {
          'records':
              states.fold<int>(
                0,
                (n, s) => n + ((s as Map)['count'] as int? ?? 0),
              ) +
              ((full['national'] as int?) ?? 0),
          'by_service': <String, dynamic>{},
          'by_source': <String, dynamic>{},
        },
      };
      final catalogJson = jsonEncode(bumped);
      final deBin = base64Encode(
        File('assets/catalog/DE.bin').readAsBytesSync(),
      );
      final usBin = base64Encode(
        File('assets/catalog/US.bin').readAsBytesSync(),
      );
      final packBytes = utf8.encode('unused-when-inline');
      final digest = sha256.convert(packBytes).toString();
      final client = MockClient((request) async {
        if (request.url.toString().contains('manifest.json')) {
          return http.Response(
            jsonEncode({
              'catalog_version': '2026.12.31',
              'pack_url': 'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/catalog-pack.zip',
              'sha256': digest,
              'files': {
                'catalog.json': catalogJson,
                'DE.bin': deBin,
                'US.bin': usBin,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response.bytes(Uint8List.fromList(packBytes), 200);
      });

      final result = await CatalogUpdateService(
        db: live,
        networkGate: NetworkGate(),
        rootDir: root,
        httpClient: client,
        onDbReopened: (path) {
          live = AppDatabase.openFile(path);
          return live!;
        },
      ).checkAndApply();

      expect(
        result.outcome,
        CatalogUpdateOutcome.updated,
        reason:
            'outcome=${result.outcome} msg=${result.message} remote=${result.remoteVersion}',
      );
      expect(result.remoteVersion, '2026.12.31');

      // Re-open from disk to prove the on-disk DB (not just the handle) kept rows.
      live?.close();
      final reopened = AppDatabase.openFile(dbPath);
      live = reopened;
      expect(reopened.getMeta(CatalogSeeder.versionKey), '2026.12.31');
      expect(reopened.getMeta('bulk_loading'), anyOf(isNull, '0'));
      expect(reopened.count(const FrequencyQuery(favoritesOnly: true)), 3);
      expect(
        reopened.query(const FrequencyQuery(text: 'CUSTOM1', limit: 5)).total,
        1,
      );
      expect(
        reopened
            .query(const FrequencyQuery(text: 'CUSTOM1', limit: 5))
            .items
            .single
            .callsign,
        'CUSTOM1',
      );
      reopened.close();
    });
  });

  group('Map receiver/terrain and filter clears', () {
    testWidgets('receiver and terrain render without overflow at 320 and 360', (
      tester,
    ) async {
      for (final width in [320.0, 360.0]) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 700);
        addTearDown(tester.view.reset);
        final root = Directory.systemTemp.createTempSync('ra_map_rt');
        addTearDown(() {
          if (root.existsSync()) root.deleteSync(recursive: true);
        });
        final db = AppDatabase.memory();
        final controller = AppController(
          await realServices(db, root, states: ['DE']),
        );
        await controller.init();
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: controller,
            child: const RadioAtlasApp(),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('Map').hitTestable());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        // Receiver and Terrain now live in the Map Filters sheet.
        expect(find.byKey(const ValueKey('map-receiver')), findsNothing);
        // Both pages keep a Filters button in the tree; tap the visible one.
        await tester.tap(
          find.byKey(const ValueKey('filters-button')).hitTestable(),
        );
        await tester.pumpAndSettle();
        final sheetScroll = find.descendant(
          of: find.byKey(const ValueKey('filters-sheet')),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('map-terrain')),
          200,
          scrollable: sheetScroll.first,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('map-receiver')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-terrain')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('map-receiver')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mobile whip').last);
        await tester.pump();
        expect(controller.receiver.kind, ReceiverKind.mobileWhip);
        await tester.tap(find.byKey(const ValueKey('map-terrain')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rural').last);
        await tester.pump();
        expect(controller.terrain, TerrainPreset.rural);
        await tester.tap(find.byKey(const ValueKey('filters-done')));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        db.close();
      }
    });

    testWidgets('All services / Any hardware / Any mode clear filters', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 900);
      addTearDown(tester.view.reset);
      final root = Directory.systemTemp.createTempSync('ra_clear');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final db = AppDatabase.memory();
      final controller = AppController(
        await realServices(db, root, states: ['DE', 'PA']),
      );
      await controller.init();
      controller.updateFilter(
        controller.filter.copyWith(
          serviceType: 'Amateur/Ham',
          hardwareProfile: HardwareProfile.analogFmHandheld,
          signalMode: SignalModeFilter.fm,
        ),
      );

      // Mount the filter bar and open the Filters sheet, where the Service,
      // Hardware and Signal mode dropdowns now live.
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: controller,
          child: MaterialApp(
            home: Scaffold(
              body: SafeArea(
                child: AtlasFilterBar(
                  showFavorites: true,
                  showReceivable: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('filters-button')));
      await tester.pumpAndSettle();

      // Multi-select groups clear through their own Clear button.
      Future<void> clearGroup(String key) async {
        final target = find.byKey(ValueKey(key));
        await tester.scrollUntilVisible(
          target,
          200,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('filters-sheet-list')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      controller.updateFilter(
        controller.filter.copyWith(
          serviceTypes: ['Amateur/Ham', 'Marine'],
          hardwareProfiles: [HardwareProfile.marineVhf],
          signalModes: [SignalModeFilter.dmr],
        ),
      );
      await tester.pumpAndSettle();

      await clearGroup('filter-service-clear');
      expect(controller.filter.services, isEmpty);

      await clearGroup('filter-hardware-clear');
      expect(controller.filter.hardware, isEmpty);

      await clearGroup('filter-signal-mode-clear');
      expect(controller.filter.signals, isEmpty);

      db.close();
    });
  });
}

String pjoin(String a, String b) {
  final sep = '/';
  return a.endsWith(sep) ? a + b : a + sep + b;
}

Future<CatalogUpdateResult> _runManifest(Map<String, Object?> manifest) async {
  final root = Directory.systemTemp.createTempSync('ra_sec');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  final db = AppDatabase.memory()
    ..setMeta(CatalogSeeder.versionKey, '2026.12.20');
  addTearDown(db.close);
  final client = MockClient((request) async {
    return http.Response(
      jsonEncode(manifest),
      200,
      headers: {'content-type': 'application/json'},
    );
  });
  return CatalogUpdateService(
    db: db,
    networkGate: NetworkGate(),
    rootDir: root,
    httpClient: client,
  ).checkAndApply();
}
