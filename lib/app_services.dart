import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core/network/connectivity_probe.dart';
import 'core/network/network_gate.dart';
import 'data/catalog/bundled_catalog.dart';
import 'data/catalog/catalog_seeder.dart';
import 'data/catalog/state_pack_downloader.dart';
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
    required this.connectivityProbe,
    required this.downloader,
    required this.loadState,
    this.usePlaceholderTiles = false,
  });

  AppDatabase db;
  final NetworkGate networkGate;
  final PackManager packManager;
  final TileCache tileCache;
  final Directory rootDir;
  final CatalogIndex index;
  final ConnectivityProbe connectivityProbe;
  final StatePackDownloader downloader;
  final StateBytesLoader loadState;
  final bool usePlaceholderTiles;

  List<StateRef> get states => index.states;
  List<CountyRef> get counties => index.counties;

  Directory get exportDir => Directory(p.join(rootDir.path, 'exports'));

  /// True on a fresh install that has not yet completed state selection.
  bool get needsFirstLaunchSetup =>
      db.getMeta(CatalogSeeder.setupCompleteKey) != '1' &&
      db.getMeta(CatalogSeeder.versionKey) == null;

  /// Swap the live DB handle after a catalog upgrade reseeded the file.
  void replaceDatabase(AppDatabase next) {
    db = next;
    packManager.replaceDatabase(next);
  }

  static Future<Uint8List> _bundledNationwide() async =>
      (await rootBundle.load('assets/catalog/US.bin')).buffer.asUint8List();

  static Future<AppServices> bootstrap({
    void Function(SeedProgress progress)? onProgress,
    ConnectivityProbe connectivityProbe = const PlatformConnectivityProbe(),
  }) async {
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory(p.join(docs.path, 'radio_atlas'))
      ..createSync(recursive: true);
    final path = p.join(root.path, 'radio_atlas.sqlite');
    final indexJson = await rootBundle.loadString(
      'assets/catalog/catalog.json',
    );
    final index = CatalogIndex.parse(indexJson);

    final gate = NetworkGate();
    final downloader = StatePackDownloader(rootDir: root, networkGate: gate);

    Future<Uint8List> loadState(String code) async {
      final upper = normalizeStateCode(code);
      if (upper == nationwideState) return _bundledNationwide();
      final cached = await downloader.readCachedState(upper);
      if (cached != null) return cached;
      final downloaded = await downloader.downloadStates([upper], index: index);
      return downloaded[upper]!.readAsBytes();
    }

    final db = AppDatabase.openFile(path);
    final storedVersion = db.getMeta(CatalogSeeder.versionKey);
    if (storedVersion != null && db.frequencyCount() > 0) {
      // Existing / upgraded install: keep current data, record loaded states,
      // and skip the first-launch picker.
      db.loadedStates();
      if (db.getMeta(CatalogSeeder.setupCompleteKey) != '1') {
        db.setMeta(CatalogSeeder.setupCompleteKey, '1');
      }
    } else {
      // Fresh install: seed only bundled nationwide channels (US.bin, ~4 KB).
      // State selection happens in FirstLaunchSetupPage.
      onProgress?.call(
        const SeedProgress(0.3, 'Preparing nationwide channels…'),
      );
      await CatalogSeeder.seedNationwideOnly(db, index, loadState);
      onProgress?.call(const SeedProgress(1, 'Ready'));
    }

    return fromParts(
      db: db,
      root: root,
      index: index,
      loadState: loadState,
      networkGate: gate,
      connectivityProbe: connectivityProbe,
      downloader: downloader,
    );
  }

  static Future<AppServices> fromParts({
    required AppDatabase db,
    required Directory root,
    required CatalogIndex index,
    required StateBytesLoader loadState,
    bool usePlaceholderTiles = false,
    NetworkGate? networkGate,
    ConnectivityProbe? connectivityProbe,
    StatePackDownloader? downloader,
  }) async {
    final gate = networkGate ?? NetworkGate();
    StrictOfflineHttpOverrides.gate = gate;
    final probe = connectivityProbe ?? const PlatformConnectivityProbe();
    final dl =
        downloader ?? StatePackDownloader(rootDir: root, networkGate: gate);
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
      cachedStateVersion: dl.cachedStateVersion,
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
      connectivityProbe: probe,
      downloader: dl,
      loadState: loadState,
      usePlaceholderTiles: usePlaceholderTiles,
    );
  }
}
