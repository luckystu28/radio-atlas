import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/frequency_record.dart';
import '../models/pack_info.dart';

/// Pack id used by nationwide channels (FRS, marine, interop and so on).
const nationwideFips = '00000';
const nationwideState = 'US';

final RegExp _stateCodePattern = RegExp(r'^[A-Z]{2}$');
final RegExp _asciiStateCodePattern = RegExp(r'^[A-Za-z]{2}$');

/// Whether [code] is exactly two uppercase ASCII letters.
bool isValidStateCode(String code) =>
    code.length == 2 && _stateCodePattern.hasMatch(code);

/// Normalizes a caller-supplied ASCII state code, rejecting anything unsafe.
String normalizeStateCode(String code) {
  if (code.length == 2 && _asciiStateCodePattern.hasMatch(code)) {
    final upper = code.toUpperCase();
    if (isValidStateCode(upper)) return upper;
  }
  throw ArgumentError.value(code, 'stateCode', 'Invalid state code');
}

/// Every state, every county and how many bundled channels each one has.
class CatalogIndex {
  CatalogIndex({
    required this.version,
    required this.services,
    required this.sources,
    required this.states,
    required this.counties,
    required this.nationalCount,
    required this.totalRecords,
    required this.recordsByService,
    required this.recordsBySource,
  }) : countiesByState = _group(counties),
       byFips = {for (final county in counties) county.countyFips: county};

  factory CatalogIndex.parse(String jsonText) {
    final map = jsonDecode(jsonText) as Map<String, dynamic>;
    final states = <StateRef>[];
    final counties = <CountyRef>[];
    for (final raw in (map['states'] as List).cast<Map<String, dynamic>>()) {
      final code = raw['code'] as String;
      if (!isValidStateCode(code)) continue;
      states.add(
        StateRef(
          code: code,
          name: raw['name'] as String,
          fips: raw['fips'] as String,
          recordCount: raw['count'] as int,
          downloadBytes: (raw['bytes'] as num?)?.toInt() ?? 0,
        ),
      );
      for (final c in (raw['counties'] as List).cast<List<dynamic>>()) {
        double at(int i) => (c[i] as num).toDouble();
        counties.add(
          CountyRef(
            stateCode: code,
            countyFips: c[0] as String,
            name: c[1] as String,
            latitude: at(2),
            longitude: at(3),
            minLat: at(4),
            maxLat: at(5),
            minLon: at(6),
            maxLon: at(7),
            recordCount: c[8] as int,
            packId: '$code-${c[0]}',
          ),
        );
      }
    }
    final totals = map['totals'] as Map<String, dynamic>;
    return CatalogIndex(
      version: map['version'] as String,
      services: (map['services'] as List).cast<String>(),
      sources: (map['sources'] as List).cast<String>(),
      states: states,
      counties: counties,
      nationalCount: map['national'] as int,
      totalRecords: totals['records'] as int,
      recordsByService: (totals['by_service'] as Map).cast<String, int>(),
      recordsBySource: (totals['by_source'] as Map).cast<String, int>(),
    );
  }

  final String version;
  final List<String> services;
  final List<String> sources;
  final List<StateRef> states;
  final List<CountyRef> counties;
  final int nationalCount;
  final int totalRecords;
  final Map<String, int> recordsByService;
  final Map<String, int> recordsBySource;
  final Map<String, List<CountyRef>> countiesByState;
  final Map<String, CountyRef> byFips;

  StateRef? stateByCode(String code) {
    for (final s in states) {
      if (s.code == code) return s;
    }
    return null;
  }

  /// Approximate compressed download size in bytes for the selected states.
  int estimatedDownloadBytes(Iterable<String> stateCodes) {
    final wanted = stateCodes.toSet();
    var total = 0;
    for (final s in states) {
      if (wanted.contains(s.code)) total += s.downloadBytes;
    }
    return total;
  }

  /// Approximate on-device SQLite storage in bytes for the selected states.
  /// The 2026.12.29 catalog measured about 454–463 bytes per record for both
  /// Pennsylvania and the full US catalog.
  int estimatedStorageBytes(
    Iterable<String> stateCodes, {
    int bytesPerRecord = 455,
  }) {
    final wanted = stateCodes.toSet();
    var rows = 0;
    for (final s in states) {
      if (wanted.contains(s.code)) rows += s.recordCount;
    }
    return rows * bytesPerRecord;
  }

  /// Counties in the order the packed files refer to them.
  List<({String fips, String name})> packOrder(String stateCode) =>
      stateCode == nationwideState
      ? const [(fips: nationwideFips, name: 'Nationwide')]
      : [
          for (final c in countiesByState[stateCode] ?? const <CountyRef>[])
            (fips: c.countyFips, name: c.name),
        ];

  static Map<String, List<CountyRef>> _group(List<CountyRef> counties) {
    final out = <String, List<CountyRef>>{};
    for (final county in counties) {
      out.putIfAbsent(county.stateCode, () => []).add(county);
    }
    return out;
  }
}

typedef StateBytesLoader = Future<Uint8List> Function(String stateCode);

/// Reads one packed state file (see tools/catalog/build_catalog.py).
class StatePackReader {
  StatePackReader(
    Uint8List packed, {
    required this.stateCode,
    required this.counties,
    required this.services,
    required this.sources,
  }) : _bytes = Uint8List.fromList(zlib.decode(packed)) {
    final header = ByteData.sublistView(_bytes);
    _heads = header.getUint32(0, Endian.little);
    _rows = header.getUint32(4, Endian.little);
    _pos = 8;
  }

  final String stateCode;
  final List<({String fips, String name})> counties;
  final List<String> services;
  final List<String> sources;
  final Uint8List _bytes;
  late final int _heads;
  late final int _rows;
  int _pos = 0;

  int get rowCount => _rows;

  Uint8List _block() {
    final size = ByteData.sublistView(_bytes, _pos).getUint32(0, Endian.little);
    final out = Uint8List.sublistView(_bytes, _pos + 4, _pos + 4 + size);
    _pos += 4 + size;
    return out;
  }

  Int64List _ints(int count) {
    final block = _block();
    final out = Int64List(count);
    var p = 0;
    for (var i = 0; i < count; i++) {
      var shift = 0;
      var value = 0;
      while (true) {
        final b = block[p++];
        value |= (b & 127) << shift;
        if (b < 128) break;
        shift += 7;
      }
      out[i] = value;
    }
    return out;
  }

  List<String> _lines() => utf8.decode(_block()).split('\n');

  static int _unzig(int v) => v.isEven ? v >> 1 : -((v + 1) >> 1);

  /// Calls [emit] for each channel, limited to [onlyFips] when given.
  void read(void Function(FrequencyRecord record) emit, {String? onlyFips}) {
    _pos = 8;
    final childCount = _ints(_heads);
    final county = _ints(_heads);
    final service = _ints(_heads);
    final source = _ints(_heads);
    final names = _lines();
    final nameIdx = _ints(_heads);
    final calls = _lines();
    final cities = _lines();
    final cityIdx = _ints(_heads);
    final lat = _ints(_heads);
    final lon = _ints(_heads);

    final freqBlock = _block();
    final freqs = <int>[];
    var p = 0;
    var hz = 0;
    while (p < freqBlock.length) {
      var shift = 0;
      var value = 0;
      while (true) {
        final b = freqBlock[p++];
        value |= (b & 127) << shift;
        if (b < 128) break;
        shift += 7;
      }
      hz += value;
      freqs.add(hz);
    }
    final freqIdx = _ints(_rows);
    final modes = _lines();
    final modeIdx = _ints(_rows);
    final erps = _lines();
    final erpIdx = _ints(_rows);
    final haat = _ints(_rows);
    final input = _ints(_rows);
    final tones = _lines();
    final toneIdx = _ints(_rows);
    final notes = _lines();
    final noteIdx = _ints(_rows);

    final erpValues = [for (final e in erps) double.tryParse(e)];
    String? text(String value) => value.isEmpty ? null : value;

    var row = 0;
    var latAcc = 0;
    var lonAcc = 0;
    for (var h = 0; h < _heads; h++) {
      if (lat[h] != 0) latAcc += _unzig(lat[h] - 1);
      if (lon[h] != 0) lonAcc += _unzig(lon[h] - 1);
      final ref = counties[county[h]];
      final wanted = onlyFips == null || onlyFips == ref.fips;
      var freq = 0;
      for (var k = 0; k < childCount[h]; k++, row++) {
        freq += _unzig(freqIdx[row]);
        if (!wanted) continue;
        final outHz = freqs[freq].toDouble();
        final inHz = input[row] == 0 ? null : freqs[input[row] - 1].toDouble();
        final tone = tones[toneIdx[row]];
        emit(
          FrequencyRecord(
            frequencyHz: outHz,
            inputFrequencyHz: inHz,
            offsetHz: inHz == null ? null : inHz - outHz,
            mode: modes[modeIdx[row]],
            tone: text(tone),
            dpl: tone.startsWith('DPL ') ? tone.substring(4) : null,
            callsign: text(calls[h]),
            licensee: text(names[nameIdx[h]]),
            serviceType: services[service[h]],
            stateCode: stateCode,
            countyName: ref.name,
            countyFips: ref.fips,
            latitude: lat[h] == 0 ? null : latAcc / 1e4,
            longitude: lon[h] == 0 ? null : lonAcc / 1e4,
            erpWatts: erpValues[erpIdx[row]],
            haatMeters: haat[row] == 0
                ? null
                : _unzig(haat[row] - 1).toDouble(),
            source: sources[source[h]],
            packId: '$stateCode-${ref.fips}',
            notes: text(notes[noteIdx[row]]),
            city: text(cities[cityIdx[h]]),
          ),
        );
      }
    }
  }
}
