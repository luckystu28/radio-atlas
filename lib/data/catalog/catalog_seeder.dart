import 'dart:async';
import 'dart:isolate';

import '../db/app_database.dart';
import 'bundled_catalog.dart';

class SeedProgress {
  const SeedProgress(this.fraction, this.message);
  final double fraction;
  final String message;
}

/// Loads the bundled catalog into SQLite once per catalog version.
class CatalogSeeder {
  static const versionKey = 'catalog_version';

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
