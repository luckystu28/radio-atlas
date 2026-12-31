import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/geo/geo_math.dart';
import '../../core/network/network_gate.dart';
import '../catalog/bundled_catalog.dart';
import '../catalog/catalog_seeder.dart';
import '../db/app_database.dart';
import '../importers/sqlite_importer.dart';
import '../models/frequency_record.dart';
import '../models/pack_info.dart';
import 'pack_install_background.dart';
import 'tile_cache.dart';

/// Installs and removes counties. A state pack is all of its counties.
class PackManager {
  PackManager({
    required this.db,
    required this.rootDir,
    required this.networkGate,
    required this.tileCache,
    required this.index,
    required this.loadState,
    this.cachedStateVersion,
  });

  AppDatabase db;
  final Directory rootDir;
  final NetworkGate networkGate;
  final TileCache tileCache;
  CatalogIndex index;
  final StateBytesLoader loadState;
  final String? Function(String code)? cachedStateVersion;

  final Map<String, bool> _paused = {};
  final Map<String, PackInfo> _active = {};
  final Map<String, PackInstallRun> _runs = {};

  Directory get packsDir => Directory(p.join(rootDir.path, 'packs'));

  void replaceDatabase(AppDatabase next) {
    db = next;
  }

  Future<void> ensureReady() async {
    if (!packsDir.existsSync()) packsDir.createSync(recursive: true);
    await tileCache.ensureReady();
  }

  /// Every state followed by its counties, with live install status.
  List<PackInfo> catalog() {
    final rows = {for (final pack in db.installedPacks()) pack.packId: pack};
    final perRecord = db.bytesPerRecord;
    final items = <PackInfo>[];
    for (final state in index.states) {
      final counties = <PackInfo>[];
      for (final ref in index.countiesByState[state.code]!) {
        final row = _active[ref.packId] ?? rows[ref.packId];
        counties.add(
          PackInfo(
            packId: ref.packId,
            stateCode: state.code,
            stateName: state.name,
            countyFips: ref.countyFips,
            countyName: ref.name,
            version: row?.version ?? index.version,
            recordCount: ref.recordCount,
            estimatedBytes: ref.recordCount * perRecord,
            actualBytes: row?.actualBytes ?? 0,
            tileBytes: row?.tileBytes ?? 0,
            status: row?.status ?? PackStatus.available,
            progress: row?.progress ?? 0,
            updatedAt: row?.updatedAt,
            error: row?.error,
            bundled: true,
          ),
        );
      }
      final id = 'state-${state.code}';
      final done = counties
          .where((c) => c.status == PackStatus.installed)
          .toList();
      final row = _active[id] ?? rows[id];
      final busy =
          row != null &&
          (row.status == PackStatus.downloading ||
              row.status == PackStatus.paused);
      items.add(
        PackInfo(
          packId: id,
          stateCode: state.code,
          stateName: state.name,
          version: index.version,
          recordCount: state.recordCount,
          estimatedBytes: state.recordCount * perRecord,
          actualBytes: done.fold(0, (sum, c) => sum + c.actualBytes),
          tileBytes:
              (row?.tileBytes ?? 0) +
              counties.fold(0, (sum, c) => sum + c.tileBytes),
          status: busy
              ? row.status
              : done.length == counties.length
              ? PackStatus.installed
              : PackStatus.available,
          progress: busy ? row.progress : done.length / counties.length,
          updatedAt: row?.updatedAt,
          bundled: true,
        ),
      );
      items.addAll(counties);
    }
    return items;
  }

  Future<PackInfo> installPack(
    String packId, {
    bool downloadTiles = true,
    void Function(PackInfo pack)? onProgress,
  }) async {
    final refs = _refs(packId);
    var info = _start(packId, refs);
    void emit(PackInfo next) {
      info = next;
      _active[packId] = next;
      onProgress?.call(next);
    }

    String? downloadedVersion;
    PackInfo finish(PackInfo done) {
      _active.remove(packId);
      db.upsertPack(done);
      onProgress?.call(done);
      return done;
    }

    if (refs.isEmpty) {
      return finish(
        info.copyWith(status: PackStatus.error, error: 'Unknown pack $packId.'),
      );
    }
    emit(info.copyWith(status: PackStatus.downloading, progress: 0.02));

    try {
      final installed = {
        for (final pack in db.installedPacks())
          if (pack.status == PackStatus.installed) pack.packId,
      };
      final wanted = refs.where((r) => !installed.contains(r.packId)).toList();
      if (wanted.isNotEmpty) {
        final stateCode = refs.first.stateCode;
        final byCounty = <String, List<FrequencyRecord>>{};
        final bytes = await loadState(stateCode);
        downloadedVersion = cachedStateVersion?.call(stateCode);
        StatePackReader(
          bytes,
          stateCode: stateCode,
          counties: index.packOrder(stateCode),
          services: index.services,
          sources: index.sources,
        ).read(
          (r) => byCounty.putIfAbsent(r.countyFips, () => []).add(r),
          onlyFips: refs.length == 1 ? refs.first.countyFips : null,
        );
        final dbPath = db.path;
        if (dbPath != null) {
          // Decode and insert on a background isolate so the Offline tab stays
          // responsive. Progress and pause are relayed over ports.
          final run = await PackInstallBackground.start(
            dbPath: dbPath,
            bytes: bytes,
            stateCode: stateCode,
            counties: index.packOrder(stateCode),
            services: index.services,
            sources: index.sources,
            wanted: [
              for (final ref in wanted)
                PackCountyJob(
                  packId: ref.packId,
                  stateCode: ref.stateCode,
                  countyFips: ref.countyFips,
                  name: ref.name,
                ),
            ],
            version: index.version,
            bytesPerRecord: db.bytesPerRecord,
            pauseBeforeStart: _paused[packId] == true,
            onProgress: (fraction) => emit(
              info.copyWith(status: PackStatus.downloading, progress: fraction),
            ),
          );
          _runs[packId] = run;
          final paused = await run.done;
          _runs.remove(packId);
          if (paused) {
            return finish(info.copyWith(status: PackStatus.paused));
          }
        } else {
          // In-memory databases (tests) cannot be opened from another isolate.
          for (var i = 0; i < wanted.length; i++) {
            final ref = wanted[i];
            final rows = byCounty[ref.countyFips] ?? const <FrequencyRecord>[];
            db.deletePackRecords(ref.packId);
            for (var at = 0; at < rows.length || at == 0; at += 250) {
              if (_paused[packId] == true) {
                // Half a county is worse than none, so back it out.
                db.deletePackRecords(ref.packId);
                return finish(info.copyWith(status: PackStatus.paused));
              }
              db.insertFrequencies(rows.skip(at).take(250).toList());
              emit(
                info.copyWith(
                  status: PackStatus.downloading,
                  progress:
                      0.05 + 0.6 * (i + at / (rows.length + 1)) / wanted.length,
                ),
              );
              await Future<void>.delayed(Duration.zero);
            }
            db.upsertPack(
              PackInfo(
                packId: ref.packId,
                stateCode: ref.stateCode,
                stateName: ref.stateCode,
                countyFips: ref.countyFips,
                countyName: ref.name,
                version: index.version,
                recordCount: rows.length,
                actualBytes: rows.length * db.bytesPerRecord,
                tileBytes: db.packById(ref.packId)?.tileBytes ?? 0,
                status: PackStatus.installed,
                progress: 1,
                updatedAt: DateTime.now().toUtc(),
              ),
            );
          }
        }
      }

      String? note;
      if (downloadTiles && !networkGate.strictOffline) {
        final bounds = boundsFor(packId)!;
        final isState = refs.length > 1 || packId.startsWith('state-');
        final result = await tileCache.downloadRegion(
          bounds: bounds,
          jobId: 'tiles-$packId',
          minZoom: isState ? 5 : 7,
          maxZoom: TileCache.zoomForBudget(
            bounds,
            minZoom: isState ? 5 : 7,
            maxZoom: isState ? 10 : 13,
          ),
          isPaused: () => _paused[packId] == true,
          onProgress: (progress) => emit(
            info.copyWith(
              status: PackStatus.downloading,
              progress: 0.65 + 0.34 * progress.fraction,
            ),
          ),
        );
        info = info.copyWith(tileBytes: result.bytes);
        if (result.paused) {
          return finish(info.copyWith(status: PackStatus.paused));
        }
        if (result.bytes == 0) {
          note =
              'Channels are saved. The map did not download; try again online.';
        }
      }
      if (refs.isNotEmpty) {
        final stateCode = refs.first.stateCode;
        final nextLoaded = db.loadedStates().toSet();
        if (wanted.isNotEmpty || !nextLoaded.contains(stateCode)) {
          CatalogSeeder.preserveStateVersions(db);
          final key = CatalogSeeder.stateVersionKey(stateCode);
          final previous = nextLoaded.contains(stateCode)
              ? db.getMeta(key)
              : null;
          final version =
              downloadedVersion ??
              (previous != null && previous.isNotEmpty
                  ? previous
                  : (db.getMeta(CatalogSeeder.versionKey) ?? index.version));
          db.setMeta(key, version);
        }
        nextLoaded.add(stateCode);
        db.setLoadedStates(nextLoaded);
      }
      final records = refs.fold(0, (sum, r) => sum + r.recordCount);
      return finish(
        info.copyWith(
          status: PackStatus.installed,
          progress: 1,
          recordCount: records,
          actualBytes: records * db.bytesPerRecord,
          updatedAt: DateTime.now().toUtc(),
          error: note,
        ),
      );
    } catch (e) {
      return finish(info.copyWith(status: PackStatus.error, error: '$e'));
    } finally {
      _active.remove(packId);
      _paused.remove(packId);
    }
  }

  Future<PackInfo> resume(
    String packId, {
    void Function(PackInfo pack)? onProgress,
  }) {
    _paused.remove(packId);
    return installPack(packId, onProgress: onProgress);
  }

  void pause(String packId) {
    _paused[packId] = true;
    _runs[packId]?.pause();
  }

  Future<void> deletePack(
    String packId, {
    bool preserveFavorites = false,
  }) async {
    final refs = _refs(packId);
    for (final ref in refs) {
      db.deletePackRecords(ref.packId, preserveFavorites: preserveFavorites);
      db.deletePackRow(ref.packId);
      await Future<void>.delayed(Duration.zero);
    }
    db.deletePackRow(packId);
    if (packId.startsWith('state-') && refs.isNotEmpty) {
      final stateCode = refs.first.stateCode;
      final nextLoaded = db.loadedStates().toSet()..remove(stateCode);
      db.setLoadedStates(nextLoaded);
      if (isValidStateCode(stateCode)) {
        db.raw.execute('DELETE FROM meta WHERE key = ?', [
          CatalogSeeder.stateVersionKey(stateCode),
        ]);
        for (final cached in [
          File(
            p.join(rootDir.path, 'catalog_cache', 'state-$stateCode.version'),
          ),
          File(p.join(rootDir.path, 'catalog_cache', 'state-$stateCode.bin')),
          File(p.join(rootDir.path, 'catalog_cache', '$stateCode.bin')),
          File(
            p.join(
              rootDir.path,
              'catalog_downloads',
              'state-$stateCode.bin.part',
            ),
          ),
        ]) {
          if (cached.existsSync()) {
            try {
              cached.deleteSync();
            } catch (_) {}
          }
        }
      }
    }
  }

  Future<int> importSqlitePack(String path, {String? packId}) async {
    final records = SqliteImporter().parseFile(path, packId: packId);
    return db.insertFrequencies(records);
  }

  StorageBreakdown storageBreakdown() {
    return StorageBreakdown(
      databaseBytes: db.databaseFileBytes(),
      packBytes: _folderBytes(packsDir),
      tileBytes: tileCache.cacheBytes(),
      exportBytes: _folderBytes(Directory(p.join(rootDir.path, 'exports'))),
      frequencyCount: db.frequencyCount(),
      installedPacks: db
          .installedPacks()
          .where((p) => p.isCounty && p.status == PackStatus.installed)
          .length,
    );
  }

  GeoBounds? boundsFor(String packId) {
    final refs = _refs(packId);
    if (refs.isEmpty) return null;
    return boundsOf(refs);
  }

  static GeoBounds boundsOf(List<CountyRef> refs) => GeoBounds(
    minLat: refs.map((c) => c.minLat).reduce((a, b) => a < b ? a : b),
    maxLat: refs.map((c) => c.maxLat).reduce((a, b) => a > b ? a : b),
    minLon: refs.map((c) => c.minLon).reduce((a, b) => a < b ? a : b),
    maxLon: refs.map((c) => c.maxLon).reduce((a, b) => a > b ? a : b),
  );

  List<CountyRef> _refs(String packId) {
    if (packId.startsWith('state-')) {
      return index.countiesByState[packId.substring(6)] ?? const [];
    }
    final ref = index.byFips[packId.split('-').last];
    return ref == null || ref.packId != packId ? const [] : [ref];
  }

  PackInfo _start(String packId, List<CountyRef> refs) {
    final county = packId.startsWith('state-') || refs.isEmpty
        ? null
        : refs.first;
    final old = db.packById(packId);
    return PackInfo(
      packId: packId,
      stateCode: refs.isEmpty ? '' : refs.first.stateCode,
      stateName: refs.isEmpty ? packId : refs.first.stateCode,
      countyFips: county?.countyFips,
      countyName: county?.name,
      version: index.version,
      actualBytes: old?.actualBytes ?? 0,
      tileBytes: old?.tileBytes ?? 0,
    );
  }

  static int _folderBytes(Directory dir) {
    if (!dir.existsSync()) return 0;
    var total = 0;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is File) total += entity.lengthSync();
    }
    return total;
  }
}
