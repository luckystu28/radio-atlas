import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import '../db/app_database.dart';
import '../models/frequency_record.dart';
import 'bundled_catalog.dart';
import 'catalog_seeder.dart';

class _Load {
  const _Load(this.code);
  final String code;
}

class _Loaded {
  const _Loaded(this.data, [this.error]);
  final TransferableTypedData? data;
  final String? error;
}

class _Done {
  const _Done(this.result);
  final int result;
}

class _Failed {
  const _Failed(this.message);
  final String message;
}

class _Job {
  const _Job({
    required this.out,
    required this.path,
    required this.index,
    required this.states,
    this.sourcePath,
    this.version,
    this.replace = false,
    this.indexJson,
    this.nationwidePath,
    this.statePaths = const {},
    this.hashes = const {},
  });

  final SendPort out;
  final String path;
  final CatalogIndex index;
  final List<String> states;
  final String? sourcePath;
  final String? version;
  final bool replace;
  final String? indexJson;
  final String? nationwidePath;
  final Map<String, String> statePaths;
  final Map<String, String> hashes;
}

typedef BackgroundProgress = void Function(
  SeedProgress progress,
  String isolateName,
);

/// Runs catalog installation and update copies away from the UI isolate.
/// For initial seeding, the loader stays on the calling isolate so it can
/// read Flutter assets.
class CatalogBackground {
  static Future<int> seed({
    required String path,
    required CatalogIndex index,
    required List<String> states,
    required StateBytesLoader loadState,
    String? version,
    BackgroundProgress? onProgress,
  }) => _run(
    (out) => _Job(
      out: out,
      path: path,
      index: index,
      states: states,
      version: version,
    ),
    loadState: loadState,
    onProgress: onProgress,
  );

  static Future<int> replace({
    required String sourcePath,
    required String path,
    required CatalogIndex index,
    required List<String> states,
    required Map<String, String> statePaths,
    required String version,
    String? indexJson,
    String? nationwidePath,
    Map<String, String> hashes = const {},
    BackgroundProgress? onProgress,
  }) => _run(
    (out) => _Job(
      out: out,
      path: path,
      sourcePath: sourcePath,
      index: index,
      states: states,
      version: version,
      replace: true,
      indexJson: indexJson,
      nationwidePath: nationwidePath,
      statePaths: statePaths,
      hashes: hashes,
    ),
    onProgress: onProgress,
  );

  /// Checkpoints the live database before the main isolate closes and swaps it.
  static Future<void> checkpoint(String path) => Isolate.run(() {
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA busy_timeout=5000;');
      db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    } finally {
      db.close();
    }
  });

  static Future<int> _run(
    _Job Function(SendPort) makeJob, {
    StateBytesLoader? loadState,
    BackgroundProgress? onProgress,
  }) async {
    final events = ReceivePort();
    final isolate = await Isolate.spawn(
      _worker,
      makeJob(events.sendPort),
      onError: events.sendPort,
      onExit: events.sendPort,
      debugName: 'radio-atlas-catalog',
    );
    SendPort? replies;
    try {
      await for (final message in events) {
        if (message is SendPort) {
          replies = message;
        } else if (message is _Load) {
          try {
            final bytes = await loadState!(message.code);
            replies!.send(_Loaded(TransferableTypedData.fromList([bytes])));
          } catch (e) {
            replies!.send(_Loaded(null, e.toString()));
          }
        } else if (message is SeedProgress) {
          onProgress?.call(message, isolate.debugName ?? '');
        } else if (message is _Done) {
          return message.result;
        } else if (message is _Failed) {
          throw StateError(message.message);
        } else if (message is List) {
          throw StateError('Catalog background work failed: ${message.first}');
        } else if (message == null) {
          throw StateError('Catalog background work stopped early.');
        }
      }
      throw StateError('Catalog background work stopped early.');
    } finally {
      events.close();
      isolate.kill();
    }
  }

  static Future<void> _worker(_Job job) async {
    final inbox = ReceivePort();
    job.out.send(inbox.sendPort);
    final incoming = StreamIterator<dynamic>(inbox);
    AppDatabase? db;

    Future<Uint8List> load(String code) async {
      if (job.replace) {
        final file = job.statePaths[code.toUpperCase()];
        if (file == null || !File(file).existsSync()) {
          throw StateError('Missing downloaded state pack for $code');
        }
        return File(file).readAsBytes();
      }
      job.out.send(_Load(code));
      if (!await incoming.moveNext()) {
        throw StateError('Catalog data loader stopped');
      }
      final response = incoming.current as _Loaded;
      if (response.error != null) throw StateError(response.error!);
      return response.data!.materialize().asUint8List();
    }

    try {
      var count = 0;
      if (!job.replace) {
        job.out.send(const SeedProgress(0, 'Preparing catalog'));
        db = AppDatabase.openFile(job.path);
        count = await CatalogSeeder.seedSelectedStates(
          db,
          job.index,
          job.states,
          load,
          versionOverride: job.version,
          onProgress: job.out.send,
        );
      } else {
        job.out.send(const SeedProgress(0, 'Copying the current catalog'));
        final source = sqlite3.open(job.sourcePath!);
        try {
          source.execute('PRAGMA busy_timeout=5000;');
          source.execute('VACUUM INTO ?', [job.path]);
        } finally {
          source.close();
        }
        final target = AppDatabase.openFile(job.path);
        db = target;

        StatePackReader? usReader;
        final nationwidePath = job.nationwidePath;
        if (nationwidePath != null && File(nationwidePath).existsSync()) {
          usReader = StatePackReader(
            await File(nationwidePath).readAsBytes(),
            stateCode: nationwideState,
            counties: job.index.packOrder(nationwideState),
            services: job.index.services,
            sources: job.index.sources,
          );
        }
        final usRows = readNationwide(target, usReader);

        var processed = 0;
        count = await CatalogSeeder.replaceStatesInPlace(
          target,
          job.index,
          job.states,
          (code) async {
            processed++;
            job.out.send(
              SeedProgress(
                processed / (job.states.length + 1),
                'Updating $code',
              ),
            );
            return load(code);
          },
          versionOverride: job.version,
        );
        for (final entry in job.hashes.entries) {
          target.setMeta('state_sha_${entry.key}', entry.value);
        }
        if (job.indexJson != null) {
          target.saveUpdatedCatalogIndex(
            job.indexJson!,
            nationwide: usReader == null ? null : usRows,
          );
        }
        if (target.getMeta(CatalogSeeder.versionKey) != job.version) {
          throw StateError('Temp catalog version mismatch');
        }
        if (target.getMeta('bulk_loading') == '1') {
          throw StateError('Temp catalog stuck in bulk_loading');
        }
        if (target.frequencyCount() <= 0) {
          throw StateError('Temp catalog empty');
        }
        target.raw.execute('PRAGMA wal_checkpoint(TRUNCATE)');
        job.out.send(const SeedProgress(1, 'Catalog updated'));
      }
      db.close();
      db = null;
      job.out.send(_Done(count));
    } catch (e) {
      db?.close();
      db = null;
      job.out.send(_Failed(e.toString()));
    } finally {
      inbox.close();
    }
  }

  static List<FrequencyRecord> readNationwide(
    AppDatabase target,
    StatePackReader? reader,
  ) {
    final rows = <FrequencyRecord>[];
    if (reader == null) return rows;
    final favorites = target.raw
        .select(
          "SELECT callsign, frequency_hz, county_fips FROM frequencies "
          "WHERE state_code = 'US' AND is_favorite = 1",
        )
        .map(
          (r) => (
            r['callsign'] as String? ?? '',
            (r['frequency_hz'] as num).toDouble(),
            r['county_fips'] as String? ?? '',
          ),
        )
        .toSet();
    reader.read((r) {
      final favorite = favorites.contains((
        r.callsign ?? '',
        r.frequencyHz,
        r.countyFips,
      ));
      rows.add(favorite ? r.copyWith(isFavorite: true) : r);
    });
    return rows;
  }
}
