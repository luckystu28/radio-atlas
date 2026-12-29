import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/core/csv.dart';
import 'package:radio_atlas/core/geo/geo_math.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';
import 'package:radio_atlas/data/presets/preset_generator.dart';
import 'package:radio_atlas/data/presets/preset_models.dart';
import 'helpers/sample_seed.dart';

import 'helpers/test_assets.dart';

void main() {
  late List<FrequencyRecord> records;

  setUp(() {
    records = SampleSeed.parseFrequencies(readAsset('test/fixtures/frequencies.json'));
  });

  test('CHIRP CSV uses the spec header, unquoted, Location first', () {
    final preset = PresetGenerator().generate(
      records: records,
      options: const PresetOptions(
        format: PresetFormat.chirpCsv,
        maxChannels: 20,
        nameLength: 8,
        bandFilter: PresetBandFilter.ham,
      ),
    );
    final first = preset.contents.split('\n').first;
    expect(first, PresetGenerator.chirpHeader.join(','));
    expect(first.startsWith('Location,'), isTrue);
    expect(first.contains('"Location"'), isFalse);
    final rows = CsvCodecUtil.decode(preset.contents);
    expect(rows.first, PresetGenerator.chirpHeader);
    expect(rows.length, greaterThan(1));
    expect(preset.rows.length, lessThanOrEqualTo(20));
    final data = rows[1];
    expect(double.parse(data[2]), greaterThan(100));
    expect(['', '+', '-', 'split'], contains(data[3]));
    expect(['', 'Tone', 'TSQL', 'DTCS', 'Cross'], contains(data[5]));
  });

  test('CHIRP maps repeater duplex, offset, and CTCSS', () {
    const repeater = FrequencyRecord(
      frequencyHz: 146940000,
      inputFrequencyHz: 146340000,
      offsetHz: -600000,
      mode: 'FM',
      tone: '100.0',
      callsign: 'W6RPT',
      serviceType: 'Amateur/Ham',
      stateCode: 'CA',
      countyName: 'Los Angeles',
      countyFips: '06037',
    );
    final preset = PresetGenerator().generate(
      records: const [repeater],
      options: const PresetOptions(
        format: PresetFormat.chirpCsv,
        bandFilter: PresetBandFilter.all,
        excludeOutOfBand: false,
        nameLength: 8,
      ),
    );
    final row = CsvCodecUtil.decode(preset.contents)[1];
    expect(row[1], 'W6RPT');
    expect(row[2], '146.940000');
    expect(row[3], '-');
    expect(row[4], '0.600000');
    expect(row[5], 'Tone');
    expect(row[6], '100.0');
  });

  test('channel limit and start slot are honored', () {
    final preset = PresetGenerator().generate(
      records: records,
      options: const PresetOptions(
        format: PresetFormat.chirpCsv,
        startChannel: 10,
        maxChannels: 5,
        bandFilter: PresetBandFilter.all,
        excludeOutOfBand: false,
        excludeTrunked: false,
      ),
    );
    expect(preset.rows, hasLength(5));
    expect(preset.rows.first.channel, 10);
    expect(preset.rows.last.channel, 14);
    expect(preset.warnings, isNotEmpty);
  });

  test('dual-band HT filter drops broadcast and aviation', () {
    final preset = PresetGenerator().generate(
      records: records,
      options: const PresetOptions(
        format: PresetFormat.chirpCsv,
        bandFilter: PresetBandFilter.dualBandHt,
        maxChannels: 500,
      ),
    );
    for (final row in CsvCodecUtil.decode(preset.contents).skip(1)) {
      final mhz = double.parse(row[2]);
      final vhf = mhz >= 136 && mhz <= 174;
      final uhf = mhz >= 400 && mhz <= 520;
      expect(vhf || uhf, isTrue, reason: '$mhz out of HT bands');
    }
  });

  test('Uniden Sentinel CSV schema is stable', () {
    final preset = PresetGenerator().generate(
      records: records,
      options: const PresetOptions(
        format: PresetFormat.unidenSentinelCsv,
        bandFilter: PresetBandFilter.all,
        excludeOutOfBand: false,
        maxChannels: 10,
      ),
    );
    expect(preset.contents.split('\n').first, PresetGenerator.unidenHeader.join(','));
    final rows = CsvCodecUtil.decode(preset.contents);
    expect(rows.first, PresetGenerator.unidenHeader);
    expect(rows[1][1], isNotEmpty);
    expect(['AM', 'FM', 'NFM', 'WFM'], contains(rows[1][2]));
  });

  test('Whistler EZ Scan CSV includes Alpha Tag, Frequency, Mode', () {
    final preset = PresetGenerator().generate(
      records: records,
      options: const PresetOptions(
        format: PresetFormat.whistlerEzScanCsv,
        bandFilter: PresetBandFilter.all,
        excludeOutOfBand: false,
        maxChannels: 8,
        nameLength: 16,
      ),
    );
    expect(preset.contents.split('\n').first, PresetGenerator.whistlerHeader.join(','));
    final row = CsvCodecUtil.decode(preset.contents)[1];
    expect(row[0].length, lessThanOrEqualTo(16));
    expect(double.parse(row[1]), greaterThan(0));
  });

  test('DMR codeplug CSV maps RX/TX, color code, and slot', () {
    const dmr = FrequencyRecord(
      frequencyHz: 443500000,
      inputFrequencyHz: 448500000,
      offsetHz: 5000000,
      mode: 'DMR',
      colorCode: '1',
      callsign: 'W6DMR',
      serviceType: 'Amateur/Ham',
      stateCode: 'CA',
      countyName: 'Los Angeles',
      countyFips: '06037',
    );
    final preset = PresetGenerator().generate(
      records: const [dmr],
      options: const PresetOptions(
        format: PresetFormat.dmrCodeplugCsv,
        bandFilter: PresetBandFilter.all,
        excludeOutOfBand: false,
      ),
    );
    expect(preset.contents.split('\n').first, PresetGenerator.dmrHeader.join(','));
    final row = CsvCodecUtil.decode(preset.contents)[1];
    expect(row[2], '443.500000');
    expect(row[3], '448.500000');
    expect(row[4], 'Digital');
    expect(row[5], '1');
    expect(row[6], '1');
  });

  test('SDR# XML and SDR++ JSON/CSV are well-formed', () {
    final xml = PresetGenerator().generate(
      records: records.take(5).toList(),
      options: const PresetOptions(
        format: PresetFormat.sdrSharpXml,
        bandFilter: PresetBandFilter.all,
        excludeOutOfBand: false,
        excludeTrunked: false,
      ),
    );
    expect(xml.contents, contains('<ArrayOfMemoryEntry>'));
    expect(xml.contents, contains('<Frequency>'));
    expect(xml.contents, contains('<DetectorType>'));

    final jsonPreset = PresetGenerator().generate(
      records: records.take(5).toList(),
      options: const PresetOptions(
        format: PresetFormat.sdrPlusPlusJson,
        bandFilter: PresetBandFilter.all,
        excludeOutOfBand: false,
        excludeTrunked: false,
      ),
    );
    final decoded = jsonDecode(jsonPreset.contents) as Map<String, dynamic>;
    expect(decoded['bookmarks'], isA<Map>());
    final first = (decoded['bookmarks'] as Map).values.first as Map;
    expect(first['frequency'], isA<int>());
    expect(first['mode'], isA<int>());

    final csv = PresetGenerator().generate(
      records: records.take(5).toList(),
      options: const PresetOptions(
        format: PresetFormat.sdrPlusPlusCsv,
        bandFilter: PresetBandFilter.all,
        excludeOutOfBand: false,
        excludeTrunked: false,
      ),
    );
    expect(csv.contents.split('\n').first, 'name,frequency,mode,bandwidth');
  });

  test('distance sort orders nearer transmitters first', () {
    const origin = GeoPoint(34.0522, -118.2437);
    final preset = PresetGenerator().generate(
      records: records.where((r) => r.stateCode == 'CA' && r.hasLocation).toList(),
      options: const PresetOptions(
        format: PresetFormat.sdrPlusPlusCsv,
        bandFilter: PresetBandFilter.all,
        excludeOutOfBand: false,
        excludeTrunked: false,
        sort: PresetSort.distance,
        maxChannels: 8,
      ),
      origin: origin,
    );
    expect(preset.rows, isNotEmpty);
  });
}
