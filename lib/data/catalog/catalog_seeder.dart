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
    ];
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
    db.setMeta(versionKey, index.version);
    onProgress?.call(const SeedProgress(1, 'Ready'));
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
      await seed(
        db,
        CatalogIndex.parse(indexJson),
        (code) async {
          out.send(code);
          await incoming.moveNext();
          return (incoming.current as TransferableTypedData)
              .materialize()
              .asUint8List();
        },
        onProgress: (p) => out.send((p.fraction, p.message)),
      );
    } finally {
      db.close();
      inbox.close();
    }
    out.send(true);
  }
}
