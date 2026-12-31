import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/data/catalog/catalog_background.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/db/app_database.dart';

import 'helpers/test_assets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('file-backed seeding and updates run in a background isolate', () async {
    final root = Directory.systemTemp.createTempSync('ra_background');
    final path = '${root.path}/catalog.sqlite';
    final copy = '${root.path}/copy.sqlite';
    final db = AppDatabase.openFile(path);
    var ticks = 0;
    final timer = Timer.periodic(
      const Duration(milliseconds: 1),
      (_) => ticks++,
    );
    addTearDown(() {
      timer.cancel();
      db.close();
      root.deleteSync(recursive: true);
    });

    final index = loadIndex();
    final progress = <SeedProgress>[];
    final isolates = <String>{};
    final count = await CatalogBackground.seed(
      path: path,
      index: index,
      states: ['DE', 'RI'],
      loadState: loadStateFile,
      onProgress: (p, isolate) {
        progress.add(p);
        isolates.add(isolate);
      },
    );
    expect(count, greaterThan(0));
    expect(db.loadedStates(), ['DE', 'RI']);
    expect(progress.last.fraction, 1);
    expect(isolates, {'radio-atlas-catalog'});
    expect(isolates, isNot(contains(Isolate.current.debugName)));
    expect(ticks, greaterThan(0));

    final favorite =
        db.raw
                .select(
                  "SELECT id FROM frequencies WHERE state_code = 'DE' LIMIT 1",
                )
                .first['id']
            as int;
    db.setFavorite(favorite, true);

    db.raw.execute(
      "UPDATE frequencies SET licensee = 'OLD-DE' WHERE state_code = 'DE'",
    );
    progress.clear();
    await CatalogBackground.replace(
      sourcePath: path,
      path: copy,
      index: index,
      states: ['DE'],
      statePaths: {'DE': 'assets/catalog/DE.bin'},
      version: '2027.03.01',
      hashes: {'DE': 'abc'},
      onProgress: (p, isolate) {
        progress.add(p);
        expect(isolate, 'radio-atlas-catalog');
      },
    );
    final updated = AppDatabase.openFile(copy);
    try {
      expect(updated.loadedStates(), ['DE', 'RI']);
      expect(updated.getMeta(CatalogSeeder.versionKey), '2027.03.01');
      expect(updated.getMeta('state_sha_DE'), 'abc');
      expect(
        updated.raw.select(
          "SELECT id FROM frequencies WHERE licensee = 'OLD-DE'",
        ),
        isEmpty,
      );
      expect(
        updated.raw.select('SELECT id FROM frequencies WHERE is_favorite = 1'),
        isNotEmpty,
      );
    } finally {
      updated.close();
    }
    expect(progress.first.message, 'Copying the current catalog');
    expect(progress.last.fraction, 1);

    await expectLater(
      CatalogBackground.seed(
        path: path,
        index: index,
        states: ['DE'],
        loadState: (code) async => throw const FileSystemException('missing'),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('memory databases still seed selected states', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    await CatalogSeeder.seedSelectedStatesInBackground(db, loadIndex(), [
      'DE',
    ], (code) async => Uint8List.fromList(await loadStateFile(code)));
    expect(db.loadedStates(), ['DE']);
  });
}
