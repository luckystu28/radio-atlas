import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/query_filter.dart';

import 'package:radio_atlas/data/catalog/catalog_seeder.dart';

import 'helpers/test_assets.dart';

void main() {
  test('EXPLAIN QUERY PLAN for multi-select on the full catalog', () async {
    final root = Directory.systemTemp.createTempSync('ra_plan');
    final db = AppDatabase.memory();
    final sw = Stopwatch()..start();
    final index = loadIndex();
    await CatalogSeeder.seed(db, index, loadStateFile);
    // ignore: avoid_print
    print(
      'PLAN seeded full catalog in ${sw.elapsedMilliseconds} ms, rows=${db.count()}',
    );

    final cases = <String, FrequencyQuery>{
      'states+services': const FrequencyQuery(
        stateCodes: ['PA', 'NJ'],
        serviceTypes: ['Amateur/Ham', 'GMRS/FRS'],
        limit: 50,
      ),
      'states+counties+bands': const FrequencyQuery(
        stateCodes: ['PA', 'NJ', 'DE'],
        countyFipsList: ['42003', '34001'],
        bands: ['vhf', 'uhf'],
        limit: 50,
      ),
      'services+custom range': const FrequencyQuery(
        serviceTypes: ['Public Safety', 'Business/Industrial'],
        minHz: 150e6,
        maxHz: 160e6,
        limit: 50,
      ),
    };
    for (final entry in cases.entries) {
      final q = entry.value;
      // Mirror AppDatabase.query SQL for the page the list loads.
      final where = <String>['1=1'];
      final args = <Object?>[];
      final states = q.states;
      final counties = q.counties;
      if (counties.isNotEmpty) {
        final parts = <String>[
          'f.county_fips IN (${List.filled(counties.length, '?').join(', ')})',
        ];
        args.addAll(counties);
        final open = states
            .where((s) => !counties.any((f) => db.countyStateOf(f) == s))
            .toList();
        if (open.isNotEmpty) {
          parts.add(
            'f.state_code IN (${List.filled(open.length, '?').join(', ')})',
          );
          args.addAll(open);
        }
        if (q.includeNationwide) parts.add("f.state_code = 'US'");
        where.add('(${parts.join(' OR ')})');
      } else if (states.isNotEmpty) {
        final values = [...states, if (q.includeNationwide) 'US'];
        where.add(
          'f.state_code IN (${List.filled(values.length, '?').join(', ')})',
        );
        args.addAll(values);
      }
      if (q.services.isNotEmpty) {
        where.add(
          'f.service_type IN (${List.filled(q.services.length, '?').join(', ')})',
        );
        args.addAll(q.services);
      }
      if (q.hasCustomRange) {
        where.add('f.frequency_hz >= ?');
        args.add(q.minHz);
        where.add('f.frequency_hz <= ?');
        args.add(q.maxHz);
      } else if (q.selectedBands.isNotEmpty) {
        final ranges = <String>[];
        for (final name in q.selectedBands) {
          final b = FrequencyBandPreset.values.byName(name);
          ranges.add('(f.frequency_hz >= ? AND f.frequency_hz <= ?)');
          args.addAll([b.minHz, b.maxHz]);
        }
        where.add('(${ranges.join(' OR ')})');
      }
      final sql =
          'SELECT f.* FROM frequencies f WHERE ${where.join(' AND ')} '
          'ORDER BY (f.frequency_hz < 30000000), f.frequency_hz, f.id LIMIT ? OFFSET ?';
      final planArgs = [...args, q.limit, 0];
      final plan = db.raw.select('EXPLAIN QUERY PLAN $sql', planArgs);
      // ignore: avoid_print
      print('PLAN [${entry.key}] ${plan.map((r) => r['detail']).join(' | ')}');
      final countSql =
          'SELECT COUNT(*) AS n FROM frequencies f WHERE ${where.join(' AND ')}';
      db.raw.select(countSql, args);
      final times = <int>[];
      var n = 0;
      for (var i = 0; i < 5; i++) {
        final t = Stopwatch()..start();
        n = db.count(q);
        db.query(q);
        times.add(t.elapsedMicroseconds);
      }
      times.sort();
      // ignore: avoid_print
      print(
        'PLAN [${entry.key}] count=$n median count+page=${(times[2] / 1000).toStringAsFixed(1)} ms',
      );
    }
    db.close();
    root.deleteSync(recursive: true);
  });
}
