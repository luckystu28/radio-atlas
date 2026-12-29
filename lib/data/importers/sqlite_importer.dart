import 'package:sqlite3/sqlite3.dart';

import '../models/frequency_record.dart';

class SqliteImporter {
  List<FrequencyRecord> parseFile(
    String path, {
    String? packId,
    int pageSize = 1000,
  }) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      return parseDatabase(db, packId: packId, pageSize: pageSize);
    } finally {
      db.close();
    }
  }

  List<FrequencyRecord> parseDatabase(
    Database db, {
    String? packId,
    int pageSize = 1000,
  }) {
    final tables = db
        .select("SELECT name FROM sqlite_master WHERE type='table'")
        .map((row) => row['name'] as String)
        .toSet();
    final table = tables.contains('frequencies')
        ? 'frequencies'
        : (tables.contains('channels') ? 'channels' : null);
    if (table == null) {
      throw const FormatException('SQLite pack is missing a frequencies table');
    }
    final records = <FrequencyRecord>[];
    var offset = 0;
    while (true) {
      final rows = db.select(
        'SELECT * FROM $table LIMIT ? OFFSET ?',
        [pageSize, offset],
      );
      if (rows.isEmpty) break;
      for (final row in rows) {
        final mapped = _normalizeRow(row, packId: packId);
        if (mapped != null) records.add(mapped);
      }
      if (rows.length < pageSize) break;
      offset += pageSize;
    }
    return records;
  }

  FrequencyRecord? _normalizeRow(Map row, {String? packId}) {
    final json = <String, dynamic>{
      for (final key in row.keys) key.toString(): row[key],
    };
    if (json['frequency_hz'] == null && json['frequency_mhz'] != null) {
      json['frequency_hz'] = (json['frequency_mhz'] as num) * 1e6;
    }
    if (json['frequency_hz'] == null && json['frequency'] != null) {
      final value = (json['frequency'] as num).toDouble();
      json['frequency_hz'] = value > 1e5 ? value : value * 1e6;
    }
    if (json['frequency_hz'] == null) return null;
    json['mode'] ??= 'FM';
    json['service_type'] ??= 'Business/Industrial';
    json['state_code'] ??= '';
    json['county_name'] ??= '';
    json['county_fips'] ??= '';
    json['pack_id'] = packId ?? json['pack_id'] ?? 'import-sqlite';
    json['source'] ??= 'sqlite-import';
    return FrequencyRecord.fromJson(json);
  }
}
