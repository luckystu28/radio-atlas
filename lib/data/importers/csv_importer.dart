import '../../core/csv.dart';
import '../models/frequency_record.dart';
import 'column_mapper.dart';

class CsvImportResult {
  const CsvImportResult({
    required this.records,
    required this.mapping,
    required this.skipped,
    required this.headers,
  });

  final List<FrequencyRecord> records;
  final ColumnMapping mapping;
  final int skipped;
  final List<String> headers;
}

class CsvImporter {
  CsvImportResult parse(
    String text, {
    ColumnMapping? mapping,
    String defaultState = '',
    String defaultCounty = '',
    String defaultFips = '',
    String source = 'csv-import',
    String? packId,
  }) {
    final rows = CsvCodecUtil.decode(text);
    if (rows.isEmpty) {
      return CsvImportResult(
        records: const [],
        mapping: ColumnMapping({}),
        skipped: 0,
        headers: const [],
      );
    }
    final headers = rows.first.map((h) => h.trim()).toList();
    final resolved = mapping ?? ColumnMapper.autoMap(headers);
    final index = {
      for (var i = 0; i < headers.length; i++) headers[i]: i,
    };
    final records = <FrequencyRecord>[];
    var skipped = 0;
    for (var r = 1; r < rows.length; r++) {
      final row = rows[r];
      String? read(String field) {
        final column = resolved.columnFor(field);
        if (column == null) return null;
        final i = index[column];
        if (i == null || i >= row.length) return null;
        final value = row[i].trim();
        return value.isEmpty ? null : value;
      }

      final freqRaw = read('frequency');
      final freqHz = _parseFrequencyHz(freqRaw);
      if (freqHz == null) {
        skipped++;
        continue;
      }
      final inputHz = _parseFrequencyHz(read('input_frequency'));
      var offsetHz = _parseOffsetHz(read('offset'));
      if (offsetHz == null && inputHz != null) {
        offsetHz = inputHz - freqHz;
      }
      records.add(
        FrequencyRecord(
          frequencyHz: freqHz,
          inputFrequencyHz: inputHz,
          offsetHz: offsetHz,
          mode: _normalizeMode(read('mode')),
          tone: read('tone'),
          dpl: read('dpl'),
          nac: read('nac'),
          colorCode: read('color_code'),
          callsign: read('callsign'),
          licensee: read('licensee'),
          agency: read('agency'),
          serviceType: _normalizeService(read('service_type')),
          stateCode: (read('state_code') ?? defaultState).toUpperCase(),
          countyName: read('county_name') ?? defaultCounty,
          countyFips: read('county_fips') ?? defaultFips,
          latitude: double.tryParse(read('latitude') ?? ''),
          longitude: double.tryParse(read('longitude') ?? ''),
          erpWatts: double.tryParse(read('erp_watts') ?? ''),
          haatMeters: _parseHaatMeters(read('haat_meters')),
          source: source,
          packId: packId ?? 'import-csv',
          notes: read('notes'),
          city: read('city'),
        ),
      );
    }
    return CsvImportResult(
      records: records,
      mapping: resolved,
      skipped: skipped,
      headers: headers,
    );
  }

  double? _parseFrequencyHz(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.replaceAll(RegExp(r'[^0-9.\-]'), '');
    final value = double.tryParse(cleaned);
    if (value == null || value <= 0) return null;
    if (value > 1e6) return value; // already Hz
    if (value > 1000) return value * 1e3; // kHz
    return value * 1e6; // MHz
  }

  double? _parseOffsetHz(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.replaceAll(RegExp(r'[^0-9.\-+]'), '');
    final value = double.tryParse(cleaned);
    if (value == null) return null;
    if (value.abs() > 1e5) return value;
    if (value.abs() > 100) return value * 1e3;
    return value * 1e6;
  }

  double? _parseHaatMeters(String? raw) {
    if (raw == null) return null;
    final value = double.tryParse(raw.replaceAll(RegExp(r'[^0-9.\-]'), ''));
    if (value == null) return null;
    // FCC HAAT is often in meters already; values under 20 are more likely km? keep as-is.
    return value;
  }

  String _normalizeMode(String? raw) {
    if (raw == null || raw.isEmpty) return 'FM';
    final upper = raw.toUpperCase();
    if (upper.contains('P25')) return 'P25';
    if (upper.contains('DMR')) return 'DMR';
    if (upper.contains('NXDN')) return 'NXDN';
    if (upper.contains('YSF') || upper.contains('C4FM')) return 'YSF';
    if (upper.contains('D-STAR') || upper.contains('DSTAR')) return 'D-STAR';
    if (upper.contains('NFM') || upper == 'FMN') return 'NFM';
    if (upper.contains('WFM') || upper.contains('FMB')) return 'WFM';
    if (upper.contains('AM')) return 'AM';
    return raw;
  }

  String _normalizeService(String? raw) {
    if (raw == null || raw.isEmpty) return 'Business/Industrial';
    final lower = raw.toLowerCase();
    if (lower.contains('public') || lower.contains('police') || lower.contains('fire')) {
      return 'Public Safety';
    }
    if (lower.contains('ham') || lower.contains('amateur')) return 'Amateur/Ham';
    if (lower.contains('broadcast') || lower.contains('fm') && lower.contains('am')) {
      return 'Broadcast FM/AM';
    }
    if (lower.contains('gmrs') || lower.contains('frs')) return 'GMRS/FRS';
    if (lower.contains('avia')) return 'Aviation';
    if (lower.contains('marine')) return 'Marine';
    if (lower.contains('noaa') || lower.contains('weather')) return 'NOAA Weather';
    return raw;
  }
}
