import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core/network/network_gate.dart';
import 'data/catalog/bundled_catalog.dart';
import 'data/catalog/catalog_seeder.dart';
import 'data/catalog/catalog_update_service.dart';
import 'data/db/app_database.dart';
import 'data/models/pack_info.dart';
import 'data/packs/pack_manager.dart';
import 'data/packs/tile_cache.dart';

class AppServices {
  AppServices({
    required this.db,
    required this.networkGate,
    required this.packManager,
    required this.tileCache,
    required this.rootDir,
    required this.index,
    this.usePlaceholderTiles = false,
  });

  AppDatabase db;
  final NetworkGate networkGate;
  final PackManager packManager;
  final TileCache tileCache;
  final Directory rootDir;
  final CatalogIndex index;
  final bool usePlaceholderTiles;

  List<StateRef> get states => index.states;
  List<CountyRef> get counties => index.counties;

  Directory get exportDir => Directory(p.join(rootDir.path, 'exports'));

  /// Swap the live DB handle after a catalog upgrade reseeded the file.
  void replaceDatabase(AppDatabase next) {
    db = next;
    packManager.replaceDatabase(next);
  }

  static Future<Uint8List> _bundledState(String code) async =>
      (await rootBundle.load('assets/catalog/$code.bin')).buffer.asUint8List();

  static Future<AppServices> bootstrap({void Function(SeedProgress progress)? onProgress}) async {
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory(p.join(docs.path, 'radio_atlas'))..createSync(recursive: true);
    final path = p.join(root.path, 'radio_atlas.sqlite');
    final indexJson = await rootBundle.loadString('assets/catalog/catalog.json');
    final index = CatalogIndex.parse(indexJson);

    var db = AppDatabase.openFile(path);
    final stored = db.getMeta(CatalogSeeder.versionKey);
    // Never overwrite a newer downloaded catalog with an older bundled snapshot.
    if (CatalogUpdateService.shouldReseedFromBundled(stored, index.version)) {
      db.close();
      await CatalogSeeder.seedFile(path, indexJson, _bundledState, onProgress: onProgress);
      db = AppDatabase.openFile(path);
    }
    return fromParts(db: db, root: root, index: index, loadState: _bundledState);
  }

  static Future<AppServices> fromParts({
    required AppDatabase db,
    required Directory root,
    required CatalogIndex index,
    required StateBytesLoader loadState,
    bool usePlaceholderTiles = false,
    NetworkGate? networkGate,
  }) async {
    final gate = networkGate ?? NetworkGate();
    StrictOfflineHttpOverrides.gate = gate;
    final tiles = TileCache(
      rootDir: Directory(p.join(root.path, 'tiles')),
      networkGate: gate,
    );
    final packs = PackManager(
      db: db,
      rootDir: root,
      networkGate: gate,
      tileCache: tiles,
      index: index,
      loadState: loadState,
    );
    await packs.ensureReady();
    Directory(p.join(root.path, 'exports')).createSync(recursive: true);
    return AppServices(
      db: db,
      networkGate: gate,
      packManager: packs,
      tileCache: tiles,
      rootDir: root,
      index: index,
      usePlaceholderTiles: usePlaceholderTiles,
    );
  }
}
