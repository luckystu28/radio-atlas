import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import '../catalog/bundled_catalog.dart';
import '../db/app_database.dart';
import '../models/frequency_record.dart';
import '../models/pack_info.dart';

/// One county to fill in during a pack install.
class PackCountyJob {
  const PackCountyJob({
    required this.packId,
    required this.stateCode,
    required this.countyFips,
    required this.name,
  });

  final String packId;
  final String stateCode;
  final String countyFips;
  final String name;
}

class _Progress {
  const _Progress(this.fraction);
  final double fraction;
}

class _Finished {
  const _Finished(this.paused);
  final bool paused;
}

class _Failed {
  const _Failed(this.message);
  final String message;
}

class _Pause {}

class _InstallJob {
  const _InstallJob({
    required this.out,
    required this.dbPath,
    required this.bytes,
    required this.stateCode,
    required this.counties,
    required this.services,
    required this.sources,
    required this.wanted,
    required this.version,
    required this.bytesPerRecord,
    required this.pauseBeforeStart,
  });

  final SendPort out;
  final String dbPath;
  final TransferableTypedData bytes;
  final String stateCode;
  final List<({String fips, String name})> counties;
  final List<String> services;
  final List<String> sources;
  final List<PackCountyJob> wanted;
  final String version;
  final int bytesPerRecord;
  final bool pauseBeforeStart;
}

/// Handle for a pack install running on a background isolate.
class PackInstallRun {
  PackInstallRun._(this.done, this._commands);

  /// Completes with true when the install was paused (and backed out).
  final Future<bool> done;
  final SendPort? _commands;

  void pause() => _commands?.send(_Pause());
}

/// Decodes a state pack and writes its county rows from a background isolate,
/// so installing a state or county from the Offline tab does not block the UI.
///
/// The worker opens its own WAL connection to [dbPath]. Pause keeps the old
/// behavior: the county being written is backed out, and counties already
/// finished stay saved.
class PackInstallBackground {
  static Future<PackInstallRun> start({
    required String dbPath,
    required Uint8List bytes,
    required String stateCode,
    required List<({String fips, String name})> counties,
    required List<String> services,
    required List<String> sources,
    required List<PackCountyJob> wanted,
    required String version,
    required int bytesPerRecord,
    required bool pauseBeforeStart,
    required void Function(double fraction) onProgress,
  }) async {
    final events = ReceivePort();
    final isolate = await Isolate.spawn(
      _worker,
      _InstallJob(
        out: events.sendPort,
        dbPath: dbPath,
        bytes: TransferableTypedData.fromList([bytes]),
        stateCode: stateCode,
        counties: counties,
        services: services,
        sources: sources,
        wanted: wanted,
        version: version,
        bytesPerRecord: bytesPerRecord,
        pauseBeforeStart: pauseBeforeStart,
      ),
      onError: events.sendPort,
      onExit: events.sendPort,
      debugName: 'radio-atlas-pack-install',
    );
    final completer = Completer<bool>();
    SendPort? commands;
    late final StreamSubscription<dynamic> sub;
    sub = events.listen((message) {
      if (message is SendPort) {
        commands = message;
      } else if (message is _Progress) {
        onProgress(message.fraction);
      } else if (message is _Finished) {
        if (!completer.isCompleted) completer.complete(message.paused);
      } else if (message is _Failed) {
        if (!completer.isCompleted) {
          completer.completeError(StateError(message.message));
        }
      } else if (message is List) {
        if (!completer.isCompleted) {
          completer.completeError(
            StateError('Pack install failed: ${message.first}'),
          );
        }
      } else if (message == null && !completer.isCompleted) {
        completer.completeError(StateError('Pack install stopped early.'));
      }
    });
    final done = completer.future.whenComplete(() async {
      await sub.cancel();
      events.close();
      isolate.kill(priority: Isolate.beforeNextEvent);
    });
    // Wait until the worker has handed over its command port so an early
    // pause is not lost.
    while (commands == null && !completer.isCompleted) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    return PackInstallRun._(done, commands);
  }

  static void _worker(_InstallJob job) {
    final inbox = ReceivePort();
    job.out.send(inbox.sendPort);
    var paused = job.pauseBeforeStart;
    inbox.listen((message) {
      if (message is _Pause) paused = true;
    });

    AppDatabase? db;
    try {
      db = AppDatabase.openFile(job.dbPath);
      final byCounty = <String, List<FrequencyRecord>>{};
      final only = job.wanted.length == 1 ? job.wanted.first.countyFips : null;
      StatePackReader(
        job.bytes.materialize().asUint8List(),
        stateCode: job.stateCode,
        counties: job.counties,
        services: job.services,
        sources: job.sources,
      ).read(
        (r) => byCounty.putIfAbsent(r.countyFips, () => []).add(r),
        onlyFips: only,
      );

      final wanted = job.wanted;
      for (var i = 0; i < wanted.length; i++) {
        final ref = wanted[i];
        final rows = byCounty[ref.countyFips] ?? const <FrequencyRecord>[];
        db.deletePackRecords(ref.packId);
        for (var at = 0; at < rows.length || at == 0; at += 250) {
          if (paused) {
            // Half a county is worse than none, so back it out.
            db.deletePackRecords(ref.packId);
            db.close();
            job.out.send(const _Finished(true));
            return;
          }
          db.insertFrequencies(rows.skip(at).take(250).toList());
          job.out.send(
            _Progress(
              0.05 + 0.6 * (i + at / (rows.length + 1)) / wanted.length,
            ),
          );
        }
        db.upsertPack(
          PackInfo(
            packId: ref.packId,
            stateCode: ref.stateCode,
            stateName: ref.stateCode,
            countyFips: ref.countyFips,
            countyName: ref.name,
            version: job.version,
            recordCount: rows.length,
            actualBytes: rows.length * job.bytesPerRecord,
            tileBytes: db.packById(ref.packId)?.tileBytes ?? 0,
            status: PackStatus.installed,
            progress: 1,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
      }
      db.close();
      job.out.send(const _Finished(false));
    } catch (e) {
      db?.close();
      job.out.send(_Failed(e.toString()));
    } finally {
      inbox.close();
    }
  }
}
