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
      final record = FrequencyRecord.fromJson(Map<String, dynamic>.from(raw as Map));
      return record.copyWith(packId: packId ?? record.packId ?? 'import-json');
    }).toList();
  }
}
