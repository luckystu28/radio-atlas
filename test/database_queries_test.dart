import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/core/geo/geo_math.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/query_filter.dart';
import 'helpers/sample_seed.dart';

import 'helpers/test_assets.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = seededMemoryDb();
  });

  tearDown(() => db.close());

  test('WAL mode is enabled for file databases', () {
    final dir = Directory.systemTemp.createTempSync('radio_atlas_wal');
    final fileDb = AppDatabase.openFile('${dir.path}/atlas.sqlite');
    addTearDown(() {
      fileDb.close();
      dir.deleteSync(recursive: true);
    });
    expect(fileDb.journalMode()?.toLowerCase(), 'wal');
  });

  test('sample seed loads multiple states and counties', () {
    expect(db.frequencyCount(), greaterThan(200));
    expect(db.stateSummaries().length, greaterThanOrEqualTo(10));
    expect(db.countySummaries('CA').length, greaterThanOrEqualTo(3));
  });

  test('filters by state, county, service, and frequency', () {
    final ca = db.query(const FrequencyQuery(stateCode: 'CA', limit: 500));
    expect(ca.items, isNotEmpty);
    expect(ca.items.every((r) => r.stateCode == 'CA'), isTrue);

    final la = db.query(const FrequencyQuery(countyFips: '06037', limit: 200));
    expect(la.items, isNotEmpty);
    expect(la.items.every((r) => r.countyFips == '06037'), isTrue);

    final ham = db.query(const FrequencyQuery(serviceType: 'Amateur/Ham', limit: 200));
    expect(ham.items.every((r) => r.serviceType == 'Amateur/Ham'), isTrue);

    final vhf = db.query(const FrequencyQuery(minHz: 144e6, maxHz: 148e6, limit: 200));
    expect(vhf.items.every((r) => r.frequencyHz >= 144e6 && r.frequencyHz <= 148e6), isTrue);
  });

  test('FTS search finds NOAA and callsigns', () {
    final noaa = db.query(const FrequencyQuery(text: 'NOAA', limit: 50));
    expect(noaa.items, isNotEmpty);
    expect(
      noaa.items.any((r) => r.serviceType == 'NOAA Weather' || (r.notes ?? '').contains('NWR')),
      isTrue,
    );
  });

  test('R-tree spatial query returns Los Angeles transmitters', () {
    const bounds = GeoBounds(
      minLat: 33.70,
      maxLat: 34.82,
      minLon: -118.95,
      maxLon: -117.65,
    );
    final hits = db.spatial(bounds, limit: 100);
    expect(hits, isNotEmpty);
    expect(hits.every((r) => r.hasLocation && bounds.contains(r.latitude!, r.longitude!)), isTrue);
  });

  test('pagination returns stable non-overlapping pages', () {
    final page1 = db.query(const FrequencyQuery(limit: 25, offset: 0));
    final page2 = db.query(const FrequencyQuery(limit: 25, offset: 25));
    expect(page1.items.length, 25);
    expect(page2.items.length, 25);
    expect(page1.total, db.frequencyCount());
    final ids1 = page1.items.map((r) => r.id).toSet();
    final ids2 = page2.items.map((r) => r.id).toSet();
    expect(ids1.intersection(ids2), isEmpty);
  });

  test('keyset pagination using afterId advances through the catalog', () {
    final first = db.query(const FrequencyQuery(limit: 10, offset: 0));
    final next = db.query(FrequencyQuery(limit: 10, afterId: first.items.last.id));
    expect(next.items.first.id, greaterThan(first.items.last.id!));
  });

  test('favorites toggle persists', () {
    final record = db.query(const FrequencyQuery(limit: 1)).items.first;
    db.setFavorite(record.id!, true);
    final favs = db.query(const FrequencyQuery(favoritesOnly: true, limit: 20));
    expect(favs.items.any((r) => r.id == record.id), isTrue);
  });

  test('re-seed is idempotent unless forced', () async {
    final before = db.frequencyCount();
    final inserted = await SampleSeed.seedIfNeeded(
      db,
      readAsset('test/fixtures/frequencies.json'),
    );
    expect(inserted, 0);
    expect(db.frequencyCount(), before);
  });
}
