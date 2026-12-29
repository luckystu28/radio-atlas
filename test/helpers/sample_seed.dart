import 'dart:convert';

import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';
import 'package:radio_atlas/data/models/pack_info.dart';

class SampleSeed {
  static List<FrequencyRecord> parseFrequencies(String jsonText) {
    final decoded = jsonDecode(jsonText) as Map<String, dynamic>;
    final records = (decoded['records'] as List).cast<Map<String, dynamic>>();
    return records.map(FrequencyRecord.fromJson).toList();
  }

  static Future<int> seedIfNeeded(
    AppDatabase db,
    String frequenciesJson, {
    bool force = false,
  }) async {
    if (!force && db.getMeta('sample_seeded') == '1' && db.frequencyCount() > 0) {
      return 0;
    }
    if (force) {
      db.raw.execute('DELETE FROM frequencies');
    }
    final records = parseFrequencies(frequenciesJson);
    final inserted = db.insertFrequencies(records);
    db.setMeta('sample_seeded', '1');
    db.setMeta('sample_version', '1.0.0');

    final byPack = <String, List<FrequencyRecord>>{};
    for (final record in records) {
      byPack.putIfAbsent(record.packId ?? 'builtin-sample', () => []).add(record);
    }
    for (final entry in byPack.entries) {
      final first = entry.value.first;
      db.upsertPack(
        PackInfo(
          packId: entry.key,
          stateCode: first.stateCode,
          stateName: first.stateCode,
          countyFips: first.countyFips,
          countyName: first.countyName,
          version: '1.0.0',
          recordCount: entry.value.length,
          estimatedBytes: entry.value.length * 512,
          actualBytes: entry.value.length * 512,
          status: PackStatus.installed,
          progress: 1,
          updatedAt: DateTime.now().toUtc(),
          bundled: true,
        ),
      );
    }
    return inserted;
  }
}
