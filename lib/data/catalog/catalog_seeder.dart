import 'dart:async';
import 'dart:isolate';

import '../db/app_database.dart';
import 'bundled_catalog.dart';
import 'catalog_background.dart';

class SeedProgress {
  const SeedProgress(this.fraction, this.message);
  final double fraction;
  final String message;
}

/// Loads the bundled catalog into SQLite once per catalog version.
class CatalogSeeder {
  static const versionKey = 'catalog_version';
  static const updatedIndexKey = 'catalog_updated_index';

  /// The index saved by the last downloaded update, if newer than [bundled].
  static CatalogIndex currentIndex(AppDatabase db, CatalogIndex bundled) {
    final saved = db.getMeta(updatedIndexKey);
    if (saved == null) return bundled;
    try {
      final parsed = CatalogIndex.parse(saved);
      if (_compareVersions(parsed.version, bundled.version) > 0) {
        return parsed;
      }
    } catch (_) {
      // Fall back to the bundled index if the saved one cannot be read.
    }
    return bundled;
  }

  static String stateVersionKey(String code) =>
      'state_version_${code.trim().toUpperCase()}';

  static void _recordStateVersions(
    AppDatabase db,
    Iterable<String> codes,
    String version,
  ) {
    for (final code in codes) {
      final upper = code.trim().toUpperCase();
      if (upper != nationwideState) db.setMeta(stateVersionKey(upper), version);
    }
  }

  /// Older databases stored only one catalog version. Preserve it for each
  /// loaded state before another state is updated to a different version.
  static void preserveStateVersions(AppDatabase db) {
    final previous = db.getMeta(versionKey);
    if (previous == null || previous.isEmpty) return;
    for (final code in db.loadedStates()) {
      final saved = db.getMeta(stateVersionKey(code));
      if (saved == null || saved.isEmpty) {
        db.setMeta(stateVersionKey(code), previous);
      }
    }
  }

  /// The data date shown in Settings, based only on currently loaded states.
  static CatalogDataDate dataDate(AppDatabase db, String bundledVersion) {
    final loaded = db
        .loadedStates()
        .where((c) => c != nationwideState)
        .toList();
    if (loaded.isEmpty) {
      final stored = db.getMeta(versionKey);
      final version =
          db.getMeta(updatedIndexKey) != null &&
              stored != null &&
              stored.isNotEmpty &&
              _compareVersions(stored, bundledVersion) > 0
          ? stored
          : bundledVersion;
      return CatalogDataDate(newest: version, oldest: version);
    }
    final versions = <String>[];
    for (final code in loaded) {
      var version = db.getMeta(stateVersionKey(code));
      if (version == null || version.isEmpty) version = db.getMeta(versionKey);
      if (version != null && version.isNotEmpty) versions.add(version);
    }
    if (versions.isEmpty) {
      return const CatalogDataDate(newest: 'unknown', oldest: 'unknown');
    }
    versions.sort(_compareVersions);
    return CatalogDataDate(newest: versions.last, oldest: versions.first);
  }

  static int _compareVersions(String a, String b) {
    if (a == b) return 0;
    List<int> parts(String v) =>
        RegExp('[0-9]+')
            .allMatches(v)
            .map((m) => int.tryParse(m.group(0)!) ?? 0)
            .toList();
    final x = parts(a);
    final y = parts(b);
    final n = x.length > y.length ? x.length : y.length;
    for (var i = 0; i < n; i++) {
      final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
      if (c != 0) return c;
    }
    return a.compareTo(b);
  }

  static bool needsSeed(AppDatabase db, CatalogIndex index) =>
      db.getMeta(versionKey) != index.version;

  /// Seeds an open database in the current isolate.
  static Future<int> seed(
    AppDatabase db,
    CatalogIndex index,
    StateBytesLoader loadState, {
    List<String>? onlyStates,
    void Function(SeedProgress progress)? onProgress,
  }) async {
    if (!needsSeed(db, index)) return 0;
    final codes = [
      nationwideState,
      ...(onlyStates ?? index.states.map((s) => s.code)),
    ].map(normalizeStateCode).toList();
    db.beginBulkLoad();
    var inserted = 0;
    for (var i = 0; i < codes.length; i++) {
      final code = codes[i];
      final reader = StatePackReader(
        await loadState(code),
        stateCode: code,
        counties: index.packOrder(code),
        services: index.services,
        sources: index.sources,
      );
      inserted += db.bulkInsert(reader.read);
      onProgress?.call(
        SeedProgress(
          0.55 * (i + 1) / codes.length,
          'Loading states: ${i + 1} of ${codes.length}',
        ),
      );
    }
    db.endBulkLoad(
      onStep: (fraction, label) =>
          onProgress?.call(SeedProgress(0.55 + 0.45 * fraction, label)),
    );
    db.markCatalogInstalled(index, onlyStates: onlyStates);
    db.setLoadedStates(onlyStates ?? index.states.map((s) => s.code));
    _recordStateVersions(db, db.loadedStates(), index.version);
    db.setMeta(versionKey, index.version);
    db.setMeta(setupCompleteKey, '1');
    onProgress?.call(const SeedProgress(1, 'Ready'));
    return inserted;
  }

  static const setupCompleteKey = 'setup_complete';

  /// Seeds only nationwide channels (US.bin) for fresh installs before or
  /// instead of downloading state packs. Does not mark setup complete.
  static Future<int> seedNationwideOnly(
    AppDatabase db,
    CatalogIndex index,
    StateBytesLoader loadState,
  ) async {
    final existingUs =
        db.raw
                .select(
                  "SELECT COUNT(*) AS n FROM frequencies WHERE state_code = 'US'",
                )
                .first['n']
            as int;
    if (existingUs > 0) return 0;
    final reader = StatePackReader(
      await loadState(nationwideState),
      stateCode: nationwideState,
      counties: index.packOrder(nationwideState),
      services: index.services,
      sources: index.sources,
    );
    final rows = <dynamic>[];
    var inserted = 0;
    reader.read((r) {
      rows.add(r);
      if (rows.length >= 250) {
        inserted += db.insertFrequencies(rows.cast());
        rows.clear();
      }
    });
    if (rows.isNotEmpty) {
      inserted += db.insertFrequencies(rows.cast());
    }
    return inserted;
  }

  /// Installs selected states in a background isolate when [db] is file-backed.
  static Future<int> seedSelectedStatesInBackground(
    AppDatabase db,
    CatalogIndex index,
    List<String> stateCodes,
    StateBytesLoader loadState, {
    String? versionOverride,
    void Function(SeedProgress progress)? onProgress,
  }) {
    final path = db.path;
    if (path == null) {
      return seedSelectedStates(
        db,
        index,
        stateCodes,
        loadState,
        versionOverride: versionOverride,
        onProgress: onProgress,
      );
    }
    return CatalogBackground.seed(
      path: path,
      index: index,
      states: stateCodes,
      loadState: loadState,
      version: versionOverride,
      onProgress: (progress, _) => onProgress?.call(progress),
    );
  }

  /// Seeds nationwide channels (if absent) plus [stateCodes], marks those
  /// states installed, and records them in loaded_states.
  static Future<int> seedSelectedStates(
    AppDatabase db,
    CatalogIndex index,
    List<String> stateCodes,
    StateBytesLoader loadState, {
    String? versionOverride,
    void Function(SeedProgress progress)? onProgress,
  }) async {
    final normalized =
        stateCodes
            .map(normalizeStateCode)
            .where((c) => c != nationwideState)
            .toSet()
            .toList()
          ..sort();

    if (normalized.isEmpty) {
      final n = await seedNationwideOnly(db, index, loadState);
      db.setLoadedStates(const []);
      db.setMeta(versionKey, versionOverride ?? index.version);
      db.setMeta(setupCompleteKey, '1');
      onProgress?.call(const SeedProgress(1, 'Ready'));
      return n;
    }

    final codes = [nationwideState, ...normalized];
    db.beginBulkLoad();
    var inserted = 0;
    for (var i = 0; i < codes.length; i++) {
      final code = codes[i];
      final reader = StatePackReader(
        await loadState(code),
        stateCode: code,
        counties: index.packOrder(code),
        services: index.services,
        sources: index.sources,
      );
      inserted += db.bulkInsert(reader.read);
      onProgress?.call(
        SeedProgress(
          0.55 * (i + 1) / codes.length,
          'Installing states: ${i + 1} of ${codes.length}',
        ),
      );
    }
    db.endBulkLoad(
      onStep: (fraction, label) =>
          onProgress?.call(SeedProgress(0.55 + 0.45 * fraction, label)),
    );
    db.markCatalogInstalled(index, onlyStates: normalized);
    db.setLoadedStates(normalized);
    _recordStateVersions(db, normalized, versionOverride ?? index.version);
    db.setMeta(versionKey, versionOverride ?? index.version);
    db.setMeta(setupCompleteKey, '1');
    onProgress?.call(const SeedProgress(1, 'Ready'));
    return inserted;
  }

  /// Replaces only [stateCodes] in [db], preserving favorites, imported rows,
  /// and all other loaded states.
  static Future<int> replaceStatesInPlace(
    AppDatabase db,
    CatalogIndex index,
    List<String> stateCodes,
    StateBytesLoader loadState, {
    String? versionOverride,
  }) async {
    final normalized =
        stateCodes
            .map(normalizeStateCode)
            .where((c) => c != nationwideState)
            .toSet()
            .toList()
          ..sort();
    preserveStateVersions(db);
    var inserted = 0;
    for (final code in normalized) {
      final favRows = db.raw
          .select(
            'SELECT callsign, frequency_hz, county_fips FROM frequencies WHERE state_code = ? AND is_favorite = 1',
            [code],
          )
          .map(
            (r) => (
              r['callsign'] as String? ?? '',
              (r['frequency_hz'] as num).toDouble(),
              r['county_fips'] as String? ?? '',
            ),
          )
          .toSet();
      db.deleteStateCatalogRows(code, preserveFavorites: false);
      final reader = StatePackReader(
        await loadState(code),
        stateCode: code,
        counties: index.packOrder(code),
        services: index.services,
        sources: index.sources,
      );
      final batch = <dynamic>[];
      reader.read((r) {
        final fav = favRows.contains((r.callsign, r.frequencyHz, r.countyFips));
        batch.add(fav ? r.copyWith(isFavorite: true) : r);
        if (batch.length >= 400) {
          inserted += db.insertFrequencies(batch.cast());
          batch.clear();
        }
      });
      if (batch.isNotEmpty) {
        inserted += db.insertFrequencies(batch.cast());
      }
      db.markCatalogInstalled(index, onlyStates: [code]);
    }
    final existing = db.loadedStates().toSet()..addAll(normalized);
    db.setLoadedStates(existing);
    final loadedVersion = versionOverride != null && versionOverride.isNotEmpty
        ? versionOverride
        : (db.getMeta(versionKey) ?? index.version);
    _recordStateVersions(db, normalized, loadedVersion);
    if (versionOverride != null && versionOverride.isNotEmpty) {
      db.setMeta(versionKey, versionOverride);
    }
    return inserted;
  }

  /// Same work on a background isolate so the setup screen keeps moving.
  static Future<void> seedFile(
    String path,
    String indexJson,
    StateBytesLoader loadState, {
    void Function(SeedProgress progress)? onProgress,
  }) async {
    final events = ReceivePort();
    final isolate = await Isolate.spawn(
      _worker,
      (events.sendPort, path, indexJson),
      onError: events.sendPort,
      onExit: events.sendPort,
    );
    SendPort? replies;
    try {
      await for (final message in events) {
        if (message is SendPort) {
          replies = message;
        } else if (message is String) {
          final bytes = await loadState(message);
          replies!.send(TransferableTypedData.fromList([bytes]));
        } else if (message is (double, String)) {
          onProgress?.call(SeedProgress(message.$1, message.$2));
        } else if (message is bool) {
          return;
        } else if (message is List) {
          throw StateError('Catalog setup failed: ${message.first}');
        } else if (message == null) {
          throw StateError('Catalog setup stopped early.');
        }
      }
    } finally {
      events.close();
      isolate.kill();
    }
  }

  static Future<void> _worker((SendPort, String, String) args) async {
    final (out, path, indexJson) = args;
    final inbox = ReceivePort();
    out.send(inbox.sendPort);
    final incoming = StreamIterator(inbox);
    final db = AppDatabase.openFile(path);
    try {
      await seed(db, CatalogIndex.parse(indexJson), (code) async {
        out.send(code);
        await incoming.moveNext();
        return (incoming.current as TransferableTypedData)
            .materialize()
            .asUint8List();
      }, onProgress: (p) => out.send((p.fraction, p.message)));
    } finally {
      db.close();
      inbox.close();
    }
    out.send(true);
  }
}

class CatalogDataDate {
  const CatalogDataDate({required this.newest, required this.oldest});

  final String newest;
  final String oldest;

  bool get mixed => newest != oldest;
  String get label => '$newest${mixed ? ' (mixed)' : ''}';
}
