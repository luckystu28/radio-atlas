import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/data/catalog/bundled_catalog.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';
import 'package:radio_atlas/data/models/query_filter.dart';

import 'helpers/test_assets.dart';

void main() {
  final index = loadIndex();

  test('index has 50 states plus DC and all 3,143 counties', () {
    expect(index.states.length, 51);
    expect(index.states.map((s) => s.code).toSet().length, 51);
    expect(index.states.any((s) => s.code == 'DC'), isTrue);
    expect(index.counties.length, 3143);
    expect(index.byFips.length, 3143);
    for (final state in index.states) {
      expect(index.countiesByState[state.code], isNotEmpty, reason: state.name);
    }
  });

  test('Pennsylvania has all 67 counties', () {
    final pa = index.countiesByState['PA']!;
    expect(pa.length, 67);
    final names = pa.map((c) => c.name).toSet();
    expect(names, containsAll(['Adams County', 'Allegheny County', 'Lancaster County', 'Philadelphia County', 'York County']));
  });

  test('every county has at least one licensed channel and sane coordinates', () {
    for (final c in index.counties) {
      expect(c.recordCount, greaterThan(0), reason: '${c.name}, ${c.stateCode}');
      expect(c.latitude, inInclusiveRange(c.minLat - 0.5, c.maxLat + 0.5), reason: c.name);
    }
  });

  test('the made-up sample data is not bundled', () {
    expect(Directory('assets/sample').existsSync(), isFalse);
    expect(index.sources, isNot(contains('builtin-sample')));
    expect(readAsset('pubspec.yaml'), isNot(contains('sample')));
  });

  group('full catalog', () {
    late Directory dir;
    late AppDatabase db;
    final timings = Stopwatch();

    setUpAll(() async {
      dir = Directory.systemTemp.createTempSync('radio_atlas_full');
      final path = '${dir.path}/atlas.sqlite';
      AppDatabase.openFile(path).close();
      timings.start();
      final messages = <String>{};
      // Runs in a worker isolate, the way the app does it.
      await CatalogSeeder.seedFile(
        path,
        readAsset('assets/catalog/catalog.json'),
        loadStateFile,
        onProgress: (p) => messages.add(p.message),
      );
      timings.stop();
      expect(messages.length, greaterThan(50));
      db = AppDatabase.openFile(path);
      // ignore: avoid_print
      print(
        'seeded ${db.frequencyCount()} in ${timings.elapsed}, '
        '${db.databaseFileBytes() ~/ 1000000} MB, ${db.bytesPerRecord} B/record',
      );
    });

    tearDownAll(() {
      db.close();
      dir.deleteSync(recursive: true);
    });

    test('row counts match the index for every county', () {
      expect(db.frequencyCount(), index.totalRecords);
      final counts = db.countsByCounty(const FrequencyQuery());
      expect(counts.length, 3143);
      for (final c in index.counties) {
        expect(counts[c.countyFips], c.recordCount, reason: c.name);
      }
      expect(db.stateSummaries().length, 52); // 51 plus nationwide
    });

    test('every row names a real source', () {
      final sources = db.raw
          .select('SELECT DISTINCT source FROM frequencies')
          .map((r) => r['source'] as String)
          .toSet();
      expect(sources, {
        'FCC ULS',
        'FCC FM Query',
        'FCC AM Query',
        'NOAA/NWS',
        'OurAirports',
        'HearHam',
        'National allocation',
      });
    });

    test('known stations are present', () {
      FrequencyRecord find(String call, double mhz) => db
          .query(FrequencyQuery(text: call, limit: 500))
          .items
          .firstWhere((r) => r.callsign == call && (r.frequencyMhz - mhz).abs() < 0.0001);
      expect(find('KDKA', 1.020).countyFips, '42003');
      expect(find('WMMR', 93.3).stateCode, 'PA');
      final phl = db.query(const FrequencyQuery(text: 'KPHL', limit: 100)).items;
      expect(phl.any((r) => r.frequencyMhz == 118.5), isTrue);
    });

    test('state and county filters can include nationwide channels', () {
      const lancaster = FrequencyQuery(countyFips: '42071', stateCode: 'PA', limit: 1);
      final local = db.query(lancaster.copyWith(includeNationwide: false)).total;
      expect(local, index.byFips['42071']!.recordCount);
      expect(db.query(lancaster).total, local + index.nationalCount);
    });

    test('typing a frequency searches by frequency', () {
      final hits = db.query(const FrequencyQuery(text: '155.34', limit: 50));
      expect(hits.total, greaterThan(100));
      expect(hits.items.every((r) => r.frequencyMhz >= 155.3399 && r.frequencyMhz < 155.35), isTrue);
      final am = db.query(const FrequencyQuery(text: '1020', limit: 50));
      expect(am.items.any((r) => r.callsign == 'KDKA'), isTrue);
    });

    test('8TAC94 pairs with its real input and has the right tone', () {
      final r = db.query(const FrequencyQuery(text: '8TAC94')).items.single;
      expect(r.frequencyMhz, 853.0125);
      expect(r.inputFrequencyHz, 808.0125e6);
      expect(r.tone, '156.7');
    });

    test('common screens stay quick', () {
      int ms(void Function() run) => (Stopwatch()..start()).also(run);
      final timings = {
        'first page': ms(() => db.query(const FrequencyQuery(limit: 40))),
        'state': ms(() => db.query(const FrequencyQuery(stateCode: 'CA', limit: 40))),
        'service': ms(() => db.query(const FrequencyQuery(serviceType: 'Public Safety', limit: 40))),
        'text': ms(() => db.query(const FrequencyQuery(text: 'police', limit: 40))),
        'map counts': ms(() => db.countsByCounty(const FrequencyQuery())),
      };
      // ignore: avoid_print
      print(timings);
      timings.forEach((name, value) => expect(value, lessThan(3000), reason: name));
    });

    test('second start does no work', () async {
      expect(CatalogSeeder.needsSeed(db, index), isFalse);
      expect(await CatalogSeeder.seed(db, index, loadStateFile), 0);
    });
  });

  test('upgrading from 1.0 drops made-up rows, keeps imports', () async {
    final db = seededMemoryDb();
    addTearDown(db.close);
    db.insertFrequencies(const [
      FrequencyRecord(
        frequencyHz: 146.52e6,
        mode: 'FM',
        serviceType: 'Amateur/Ham',
        stateCode: 'DE',
        countyName: 'Kent County',
        countyFips: '10001',
        callsign: 'MYIMPORT',
        source: 'my file',
      ),
    ]);
    await CatalogSeeder.seed(db, index, loadStateFile, onlyStates: ['DE']);
    final de = index.states.firstWhere((s) => s.code == 'DE');
    expect(db.frequencyCount(), de.recordCount + index.nationalCount + 1);
    expect(db.query(const FrequencyQuery(text: 'MYIMPORT')).total, 1);
    expect(
      db.raw.select("SELECT COUNT(*) AS n FROM frequencies WHERE source = 'builtin-sample'").first['n'],
      0,
    );
  });

  test('packed file decodes to the published count', () async {
    final reader = StatePackReader(
      await loadStateFile('PA'),
      stateCode: 'PA',
      counties: index.packOrder('PA'),
      services: index.services,
      sources: index.sources,
    );
    final fips = <String>{};
    var n = 0;
    reader.read((r) {
      n++;
      fips.add(r.countyFips);
    });
    expect(n, index.states.firstWhere((s) => s.code == 'PA').recordCount);
    expect(fips.length, 67);
  });
}

extension on Stopwatch {
  int also(void Function() run) {
    run();
    return elapsedMilliseconds;
  }
}
