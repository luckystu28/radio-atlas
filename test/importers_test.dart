import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/importers/column_mapper.dart';
import 'package:radio_atlas/data/importers/csv_importer.dart';
import 'package:radio_atlas/data/importers/json_importer.dart';
import 'package:radio_atlas/data/importers/sqlite_importer.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';
import 'package:radio_atlas/data/presets/preset_importer.dart';

import 'helpers/test_assets.dart';

void main() {
  test('RadioReference-style CSV auto-maps and parses', () {
    final csv = readAsset('test/fixtures/radio_reference_sample.csv');
    final result = CsvImporter().parse(csv);
    expect(result.mapping.columnFor('frequency'), 'Output Frequency');
    expect(result.mapping.columnFor('county_name'), 'County');
    expect(result.records, isNotEmpty);
    expect(result.records.first.frequencyHz, greaterThan(1e6));
    expect(result.records.first.countyName, isNotEmpty);
  });

  test('FCC ULS pipe-delimited CSV parses', () {
    final csv = readAsset('test/fixtures/fcc_uls_sample.csv');
    final result = CsvImporter().parse(csv);
    expect(result.records, isNotEmpty);
    expect(result.records.first.callsign, isNotEmpty);
    expect(result.records.first.stateCode, isNotEmpty);
  });

  test('column mapper recognizes aliases', () {
    final mapping = ColumnMapper.autoMap([
      'Output Frequency',
      'Input Frequency',
      'Callsign',
      'County',
      'State',
      'Lat',
      'Long',
    ]);
    expect(mapping.columnFor('frequency'), 'Output Frequency');
    expect(mapping.columnFor('input_frequency'), 'Input Frequency');
    expect(mapping.columnFor('latitude'), 'Lat');
  });

  test('JSON importer reads sample catalog records', () {
    final records = JsonImporter().parse(readAsset('test/fixtures/frequencies.json'));
    expect(records.length, greaterThan(200));
    expect(records.first.serviceType, isNotEmpty);
  });

  test('SQLite importer pages through a pack database', () {
    final dir = Directory.systemTemp.createTempSync('radio_atlas_sqlite_import');
    addTearDown(() => dir.deleteSync(recursive: true));
    final packPath = '${dir.path}/pack.sqlite';
    final pack = AppDatabase.openFile(packPath);
    pack.insertFrequencies([
      const FrequencyRecord(
        frequencyHz: 146940000,
        mode: 'FM',
        serviceType: 'Amateur/Ham',
        stateCode: 'CA',
        countyName: 'Los Angeles',
        countyFips: '06037',
        callsign: 'W6TEST',
        latitude: 34.05,
        longitude: -118.24,
      ),
    ]);
    pack.close();

    final imported = SqliteImporter().parseFile(packPath);
    expect(imported, hasLength(1));
    expect(imported.first.callsign, 'W6TEST');
    expect(imported.first.frequencyHz, 146940000);
  });

  test('CHIRP CSV import restores duplex and tone', () {
    const csv = '''
Location,Name,Frequency,Duplex,Offset,Tone,rToneFreq,cToneFreq,DtcsCode,DtcsPolarity,RxDtcsCode,CrossMode,Mode,TStep,Skip,Power,Comment,URCALL,RPT1CALL,RPT2CALL,DVCODE
1,W6RPT,146.940000,-,0.600000,Tone,100.0,100.0,023,NN,023,Tone->Tone,FM,5.00,,5.0W,2m repeater,,,,
''';
    final records = PresetImporter().parseChirpCsv(csv, stateCode: 'CA');
    expect(records, hasLength(1));
    expect(records.first.frequencyHz, closeTo(146940000, 1));
    expect(records.first.offsetHz, closeTo(-600000, 1));
    expect(records.first.tone, '100.0');
  });
}
