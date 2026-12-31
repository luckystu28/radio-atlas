import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:radio_atlas/core/network/connectivity_probe.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/catalog/catalog_update_service.dart';
import 'package:radio_atlas/data/db/app_database.dart';

import 'helpers/test_assets.dart';

const base =
    'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String digest(List<int> b) => sha256.convert(b).toString();

  for (final fileDb in [false, true]) {
    for (final scenario in [
      'nationwide separate assets',
      'nationwide legacy zip',
      'one state legacy zip',
    ]) {
      for (final manual
          in scenario == 'one state legacy zip' ? [true] : [true, false]) {
        test('update refreshes only chosen states: $scenario '
            '(file DB: $fileDb, manual: $manual)', () async {
          final root = Directory.systemTemp.createTempSync('ra_update_scope');
          final dbPath = '${root.path}/catalog.sqlite';
          var db = fileDb ? AppDatabase.openFile(dbPath) : AppDatabase.memory();
          addTearDown(() {
            db.close();
            root.deleteSync(recursive: true);
          });

          final initial = loadIndex();
          final oneState = scenario == 'one state legacy zip';
          final selected = oneState ? ['DE'] : <String>[];
          await CatalogSeeder.seedSelectedStates(
            db,
            initial,
            selected,
            loadStateFile,
          );

          // Insert a Maryland row directly to verify fallback preserves data
          // that it was not asked to replace.
          if (oneState) {
            db.raw.execute(
              "INSERT INTO frequencies (frequency_hz, mode, service_type, "
              "state_code, county_name, county_fips, callsign, source, pack_id) "
              "VALUES (146000000, 'FM', 'Amateur/Ham', 'MD', 'Test', '24001', "
              "'KEEP-MD', 'FCC ULS', 'MD-24001')",
            );
          }

          // Old nationwide data must be replaced by the downloaded US pack.
          final usCount = db.raw
              .select(
                "SELECT COUNT(*) AS n FROM frequencies WHERE state_code = 'US'",
              )
              .first['n'];
          db.raw.execute(
            "UPDATE frequencies SET licensee = 'OLD-US' WHERE state_code = 'US'",
          );
          final deCount = db.raw
              .select(
                "SELECT COUNT(*) AS n FROM frequencies WHERE state_code = 'DE'",
              )
              .first['n'];
          db.raw.execute(
            "UPDATE frequencies SET licensee = 'OLD-DE' WHERE state_code = 'DE'",
          );

          final full = jsonDecode(
            File('assets/catalog/catalog.json').readAsStringSync(),
          ) as Map<String, dynamic>;
          full['version'] = '2027.03.01';
          full['states'] = (full['states'] as List)
              .where((s) => ['DE', 'RI'].contains((s as Map)['code']))
              .toList();
          final catalog = utf8.encode(jsonEncode(full));
          final us = File('assets/catalog/US.bin').readAsBytesSync();
          final de = File('assets/catalog/DE.bin').readAsBytesSync();
          final archive = Archive()
            ..addFile(ArchiveFile.bytes('catalog.json', catalog))
            ..addFile(ArchiveFile.bytes('US.bin', us))
            ..addFile(ArchiveFile.bytes('DE.bin', de));
          // An unselected state must neither be extracted nor installed.
          archive.addFile(
            ArchiveFile.bytes(
              'RI.bin',
              File('assets/catalog/RI.bin').readAsBytesSync(),
            ),
          );
          final zip = ZipEncoder().encodeBytes(archive);

          Map<String, dynamic> entry(String name, List<int> bytes) => {
            'file': name,
            'url': '$base$name',
            'sha256': digest(bytes),
            'size': bytes.length,
          };
          final separate = scenario == 'nationwide separate assets';
          final manifest = <String, dynamic>{
            'catalog_version': '2027.03.01',
            'pack_url': '${base}catalog-pack.zip',
            'sha256': digest(zip),
            'pack_size': zip.length,
            if (separate) ...{
              'catalog_json': entry('catalog.json', catalog),
              'us': entry('US.bin', us),
              'states': {'DE': entry('state-DE.bin', de)},
            },
          };

          final requests = <String>[];
          final client = MockClient((request) async {
            final url = request.url.toString();
            if (url == CatalogUpdateService.defaultManifestUrl) {
              requests.add('manifest.json');
              return http.Response(jsonEncode(manifest), 200);
            }
            final name = url.substring(base.length);
            requests.add(name);
            final Map<String, List<int>> payloads = {
              'catalog-pack.zip': zip,
              'catalog.json': catalog,
              'US.bin': us,
              'state-DE.bin': de,
            };
            final payload = payloads[name];
            return payload == null
                ? http.Response('not found', 404)
                : http.Response.bytes(payload, 200);
          });
          addTearDown(client.close);

          final service = CatalogUpdateService(
            db: db,
            networkGate: NetworkGate(),
            rootDir: root,
            index: initial,
            httpClient: client,
            connectivityProbe: FakeConnectivityProbe(
              NetworkStatus.wifiUnmetered,
            ),
            onDbReopened: (path) {
              db = AppDatabase.openFile(path);
              return db;
            },
          );
          if (separate) {
            final pending = await service.inspectUpdate();
            expect(pending.statesToUpdate, isEmpty);
            expect(pending.downloadBytes, catalog.length + us.length);
            requests.clear();
          }

          final result = await service.checkAndApply(manual: manual);
          expect(
            result.outcome,
            CatalogUpdateOutcome.updated,
            reason: result.message,
          );
          expect(db.loadedStates(), selected);
          expect(result.updatedStates, selected);
          expect(db.getMeta(CatalogSeeder.versionKey), '2027.03.01');

          final dataStates = db.raw
              .select(
                "SELECT DISTINCT state_code FROM frequencies "
                "WHERE state_code != 'US' ORDER BY state_code",
              )
              .map((r) => r['state_code'] as String)
              .toList();
          expect(dataStates, oneState ? ['DE', 'MD'] : isEmpty);
          if (oneState) {
            expect(
              db.raw
                  .select(
                    "SELECT callsign FROM frequencies WHERE state_code = 'MD'",
                  )
                  .map((r) => r['callsign']),
              ['KEEP-MD'],
            );
            expect(
              db.getMeta(CatalogSeeder.stateVersionKey('DE')),
              '2027.03.01',
            );
          }
          expect(
            db.raw.select(
              "SELECT licensee FROM frequencies WHERE licensee IN ('OLD-US', 'OLD-DE')",
            ),
            isEmpty,
          );
          expect(
            db.raw
                .select(
                  "SELECT COUNT(*) AS n FROM frequencies WHERE state_code = 'US'",
                )
                .first['n'],
            usCount,
          );
          expect(
            db.raw
                .select(
                  "SELECT COUNT(*) AS n FROM frequencies WHERE state_code = 'DE'",
                )
                .first['n'],
            deCount,
          );
          expect(
            db.getMeta(CatalogSeeder.updatedIndexKey),
            utf8.decode(catalog),
          );
          expect(CatalogSeeder.currentIndex(db, initial).version, '2027.03.01');

          final installed = db.installedPacks().map((p) => p.stateCode).toSet();
          expect(installed, selected.toSet());

          if (separate) {
            expect(requests, containsAll(['catalog.json', 'US.bin']));
            expect(requests, isNot(contains('catalog-pack.zip')));
            expect(requests, isNot(contains('state-DE.bin')));
          } else {
            expect(requests, contains('catalog-pack.zip'));
          }
          final staging = Directory('${root.path}/catalog_update_staging');
          if (staging.existsSync()) {
            final names = staging
                .listSync(recursive: true)
                .whereType<File>()
                .map((f) => f.uri.pathSegments.last)
                .toSet();
            expect(
              names.difference({
                'catalog.json',
                'US.bin',
                if (oneState) 'DE.bin',
              }),
              isEmpty,
            );
          }
        });
      }
    }
  }
}
