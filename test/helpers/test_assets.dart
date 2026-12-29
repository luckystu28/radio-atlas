import 'dart:io';
import 'dart:typed_data';

import 'package:radio_atlas/app_services.dart';
import 'package:radio_atlas/data/catalog/bundled_catalog.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/db/app_database.dart';

import 'sample_seed.dart';

String readAsset(String relative) => File(relative).readAsStringSync();

/// Small made-up dataset for query tests. It never ships in the app.
AppDatabase seededMemoryDb() {
  final db = AppDatabase.memory();
  SampleSeed.seedIfNeeded(db, readAsset('test/fixtures/frequencies.json'));
  return db;
}

CatalogIndex loadIndex() => CatalogIndex.parse(readAsset('assets/catalog/catalog.json'));

Future<Uint8List> loadStateFile(String code) async =>
    File('assets/catalog/$code.bin').readAsBytesSync();

/// Real services over the bundled catalog, seeded with a few states.
Future<AppServices> realServices(
  AppDatabase db,
  Directory root, {
  List<String> states = const ['DE'],
}) async {
  final index = loadIndex();
  await CatalogSeeder.seed(db, index, loadStateFile, onlyStates: states);
  return AppServices.fromParts(
    db: db,
    root: root,
    index: index,
    loadState: loadStateFile,
    usePlaceholderTiles: true,
  );
}
