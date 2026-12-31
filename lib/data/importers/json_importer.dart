import 'dart:convert';

import '../models/frequency_record.dart';

class JsonImporter {
  List<FrequencyRecord> parse(String text, {String? packId}) {
    final decoded = jsonDecode(text);
    final List records;
    if (decoded is List) {
      records = decoded;
    } else if (decoded is Map && decoded['records'] is List) {
      records = decoded['records'] as List;
    } else if (decoded is Map && decoded['frequencies'] is List) {
      records = decoded['frequencies'] as List;
    } else {
      throw const FormatException('JSON import expects a list or {records:[...]}');
    }
    return records.map((raw) {
      if (raw is! Map) {
        throw const FormatException('Every JSON import record must be an object');
      }
      final record = FrequencyRecord.fromJson(<String, dynamic>{
        for (final entry in raw.entries) entry.key.toString(): entry.value,
      });
      return record.copyWith(packId: packId ?? record.packId ?? 'import-json');
    }).toList();
  }
}
