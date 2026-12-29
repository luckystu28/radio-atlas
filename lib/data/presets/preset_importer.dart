import '../../core/csv.dart';
import '../models/frequency_record.dart';
import 'preset_generator.dart';

class PresetImporter {
  List<FrequencyRecord> parseChirpCsv(
    String text, {
    String stateCode = '',
    String countyName = '',
    String countyFips = '',
  }) {
    final rows = CsvCodecUtil.decode(text);
    if (rows.isEmpty) return const [];
    final header = rows.first.map((h) => h.trim()).toList();
    if (header.isEmpty || header.first != 'Location') {
      throw const FormatException('CHIRP CSV must start with a Location column');
    }
    int idx(String name) => header.indexOf(name);
    final records = <FrequencyRecord>[];
    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      String cell(String name) {
        final index = idx(name);
        if (index < 0 || index >= row.length) return '';
        return row[index].trim();
      }

      final freqMhz = double.tryParse(cell('Frequency'));
      if (freqMhz == null) continue;
      final duplex = cell('Duplex');
      final offsetMhz = double.tryParse(cell('Offset')) ?? 0;
      double? inputHz;
      double? offsetHz;
      if (duplex == '+') {
        offsetHz = offsetMhz * 1e6;
        inputHz = (freqMhz + offsetMhz) * 1e6;
      } else if (duplex == '-') {
        offsetHz = -offsetMhz * 1e6;
        inputHz = (freqMhz - offsetMhz) * 1e6;
      } else if (duplex == 'split') {
        inputHz = offsetMhz * 1e6;
        offsetHz = inputHz - freqMhz * 1e6;
      }
      final toneMode = cell('Tone');
      String? tone;
      String? dpl;
      if (toneMode == 'DTCS') {
        dpl = cell('DtcsCode');
      } else if (toneMode == 'Tone' || toneMode == 'TSQL') {
        tone = cell('rToneFreq');
      }
      records.add(
        FrequencyRecord(
          frequencyHz: freqMhz * 1e6,
          inputFrequencyHz: inputHz,
          offsetHz: offsetHz,
          mode: cell('Mode').isEmpty ? 'FM' : cell('Mode'),
          tone: tone,
          dpl: dpl,
          callsign: cell('Name'),
          serviceType: 'Amateur/Ham',
          stateCode: stateCode,
          countyName: countyName,
          countyFips: countyFips,
          notes: cell('Comment'),
          source: 'chirp-import',
          packId: 'import-chirp',
        ),
      );
    }
    return records;
  }

  bool looksLikeChirp(String text) {
    final first = text.split(RegExp(r'\r?\n')).first.trim();
    return first.startsWith('Location,Name,Frequency') ||
        first == PresetGenerator.chirpHeader.join(',');
  }
}
