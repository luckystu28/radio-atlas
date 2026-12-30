import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../core/network/network_gate.dart';
import '../db/app_database.dart';
import 'bundled_catalog.dart';
import 'catalog_seeder.dart';

/// Result of a background (or manual) catalog update check.
enum CatalogUpdateOutcome {
  upToDate,
  updated,
  blockedOffline,
  failedSilently,
  skipped,
}

class CatalogUpdateResult {
  const CatalogUpdateResult({
    required this.outcome,
    this.remoteVersion,
    this.localVersion,
    this.message,
  });

  final CatalogUpdateOutcome outcome;
  final String? remoteVersion;
  final String? localVersion;
  final String? message;

  bool get didUpdate => outcome == CatalogUpdateOutcome.updated;
}

/// Non-blocking, offline-first catalog freshness checker.
class CatalogUpdateService {
  CatalogUpdateService({
    required this.db,
    required this.networkGate,
    required this.rootDir,
    this.manifestUrl = defaultManifestUrl,
    this.httpClient,
    this.timeout = const Duration(seconds: 8),
    this.onDbReopened,
    this.trustedPackOrigins = const [defaultTrustedOrigin],
  });

  static const defaultManifestUrl =
      'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/manifest.json';

  static const defaultTrustedOrigin = 'https://github.com/luckystu28/radio-atlas/';

  static final RegExp sha256Pattern = RegExp(r'^[0-9a-fA-F]{64}$');

  final AppDatabase db;
  final NetworkGate networkGate;
  final Directory rootDir;
  final String manifestUrl;
  final http.Client? httpClient;
  final Duration timeout;
  final FutureOr<AppDatabase> Function(String path)? onDbReopened;
  final List<String> trustedPackOrigins;

  bool _inFlight = false;

  Directory get _stagingDir =>
      Directory(p.join(rootDir.path, 'catalog_update_staging'));

  String? get localVersion => db.getMeta(CatalogSeeder.versionKey);

  /// Returns true when [remote] is strictly newer than [local].
  static bool isNewer(String remote, String local) {
    final a = _parts(remote);
    final b = _parts(local);
    final n = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < n; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) return av > bv;
    }
    return false;
  }

  static List<int> _parts(String version) => version
      .split(RegExp(r'[^0-9]+'))
      .where((p) => p.isNotEmpty)
      .map(int.parse)
      .toList();

  /// True when [stored] is missing or [bundled] is strictly newer than [stored].
  static bool shouldReseedFromBundled(String? stored, String bundled) {
    if (stored == null || stored.trim().isEmpty) return true;
    return isNewer(bundled, stored);
  }

  Future<CatalogUpdateResult> checkInBackground({
    void Function(CatalogUpdateResult result)? onDone,
  }) async {
    try {
      final result = await checkAndApply();
      onDone?.call(result);
      return result;
    } catch (_) {
      const silent = CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.failedSilently,
        message: 'Unexpected error during catalog update',
      );
      onDone?.call(silent);
      return silent;
    }
  }

  Future<CatalogUpdateResult> checkAndApply() async {
    if (_inFlight) {
      return const CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.skipped,
        message: 'Update already in progress',
      );
    }
    if (networkGate.strictOffline) {
      return CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.blockedOffline,
        localVersion: localVersion,
        message: 'Strict Offline Mode blocked catalog update check',
      );
    }

    _inFlight = true;
    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      networkGate.ensureOnline('catalog update check');
      final manifest = await _fetchManifest(client);
      if (manifest == null) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.failedSilently,
          localVersion: localVersion,
          message: 'Manifest unreachable or invalid',
        );
      }

      final remoteVersion = manifest['catalog_version'] as String? ??
          manifest['version'] as String?;
      if (remoteVersion == null || remoteVersion.isEmpty) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.failedSilently,
          localVersion: localVersion,
          message: 'Manifest missing catalog_version',
        );
      }

      final local = localVersion;
      if (local != null && !isNewer(remoteVersion, local)) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.upToDate,
          remoteVersion: remoteVersion,
          localVersion: local,
        );
      }

      final packUrl = manifest['pack_url'] as String? ??
          manifest['url'] as String?;
      final expectedSha = manifest['sha256'] as String?;
      if (packUrl == null || packUrl.isEmpty) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.failedSilently,
          remoteVersion: remoteVersion,
          localVersion: local,
          message: 'Manifest missing pack_url',
        );
      }
      if (expectedSha == null || !sha256Pattern.hasMatch(expectedSha)) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.failedSilently,
          remoteVersion: remoteVersion,
          localVersion: local,
          message: 'Manifest missing or invalid sha256',
        );
      }
      if (!_isTrustedPackUrl(packUrl)) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.failedSilently,
          remoteVersion: remoteVersion,
          localVersion: local,
          message: 'Untrusted pack_url',
        );
      }

      networkGate.ensureOnline('catalog pack download');
      final packBytes = await _downloadBytes(client, packUrl);
      if (packBytes == null) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.failedSilently,
          remoteVersion: remoteVersion,
          localVersion: local,
          message: 'Pack download failed',
        );
      }

      final actual = sha256.convert(packBytes).toString();
      if (actual != expectedSha.toLowerCase()) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.failedSilently,
          remoteVersion: remoteVersion,
          localVersion: local,
          message: 'SHA-256 mismatch',
        );
      }

      await _applyPack(packBytes, remoteVersion, manifest);
      return CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.updated,
        remoteVersion: remoteVersion,
        localVersion: local,
      );
    } on OfflineBlockedException {
      return CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.blockedOffline,
        localVersion: localVersion,
      );
    } catch (_) {
      return CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.failedSilently,
        localVersion: localVersion,
      );
    } finally {
      _inFlight = false;
      if (ownsClient) client.close();
    }
  }

  bool _isTrustedPackUrl(String url) {
    Uri uri;
    try {
      uri = Uri.parse(url);
    } catch (_) {
      return false;
    }
    if (uri.scheme != 'https') return false;
    if (uri.host.isEmpty) return false;
    final normalized = uri.toString();
    for (final origin in trustedPackOrigins) {
      if (normalized.startsWith(origin)) return true;
    }
    return false;
  }

  Future<Map<String, dynamic>?> _fetchManifest(http.Client client) async {
    try {
      final response =
          await client.get(Uri.parse(manifestUrl)).timeout(timeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<List<int>?> _downloadBytes(http.Client client, String url) async {
    try {
      if (!_isTrustedPackUrl(url)) return null;
      final response = await client.get(Uri.parse(url)).timeout(timeout);
      if (response.statusCode != 200) return null;
      // Reject if the client followed a redirect to an untrusted final URL.
      if (!_isTrustedPackUrl(response.request?.url.toString() ?? url)) {
        return null;
      }
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  /// Rejects absolute paths, drive prefixes, backslashes, and `..`.
  static String safeRelativePath(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw StateError('Empty archive path');
    }
    if (trimmed.contains(String.fromCharCode(92))) {
      throw StateError('Backslash path rejected: $name');
    }
    if (trimmed.startsWith('/') || trimmed.startsWith('~')) {
      throw StateError('Absolute path rejected: $name');
    }
    if (RegExp(r'^[A-Za-z]:').hasMatch(trimmed)) {
      throw StateError('Drive path rejected: $name');
    }
    final parts = p.posix.split(trimmed);
    if (parts.any((part) => part == '..')) {
      throw StateError('Path traversal rejected: $name');
    }
    return p.posix.joinAll(parts.where((part) => part.isNotEmpty && part != '.'));
  }

  File _safeStagingFile(String name) {
    final relative = safeRelativePath(name);
    final stagingRoot = p.normalize(_stagingDir.absolute.path);
    final dest = File(p.normalize(p.join(stagingRoot, relative)));
    if (!p.isWithin(stagingRoot, dest.path) && dest.path != stagingRoot) {
      throw StateError('Resolved path escaped staging: $name');
    }
    return dest;
  }

  Future<void> _applyPack(
    List<int> bytes,
    String remoteVersion,
    Map<String, dynamic> manifest,
  ) async {
    if (_stagingDir.existsSync()) {
      _stagingDir.deleteSync(recursive: true);
    }
    _stagingDir.createSync(recursive: true);

    final inline = manifest['files'];
    if (inline is Map) {
      for (final entry in inline.entries) {
        final name = entry.key.toString();
        final content = entry.value;
        final dest = _safeStagingFile(name);
        dest.parent.createSync(recursive: true);
        if (content is String) {
          if (name.endsWith('.json')) {
            await dest.writeAsString(content);
          } else {
            await dest.writeAsBytes(base64Decode(content));
          }
        }
      }
    } else {
      final archive = ZipDecoder().decodeBytes(bytes);
      for (final file in archive) {
        if (!file.isFile) continue;
        final dest = _safeStagingFile(file.name);
        dest.parent.createSync(recursive: true);
        await dest.writeAsBytes(file.content as List<int>);
      }
    }

    final indexFile = File(p.join(_stagingDir.path, 'catalog.json'));
    if (!indexFile.existsSync()) {
      throw StateError('Staging pack missing catalog.json');
    }
    final indexJson = await indexFile.readAsString();
    final index = CatalogIndex.parse(indexJson);

    Future<Uint8List> loadState(String code) async =>
        File(p.join(_stagingDir.path, '$code.bin')).readAsBytesSync();

    final dbPath = db.path;
    if (dbPath == null) {
      // In-memory: seed in place. CatalogSeeder only clears catalog rows and
      // restores favorites; callers that need crash-safety use file-backed DBs.
      await CatalogSeeder.seed(db, index, loadState);
      return;
    }

    // File-backed: seed into a temporary DB first, then atomically swap files
    // so a mid-apply failure never leaves the live DB closed/empty/bulk_loading.
    //
    // IMPORTANT: the live DB uses WAL mode. A plain File.copy of the main
    // *.sqlite file drops recent commits that still sit only in *-wal
    // (favorites / imported rows). Use VACUUM INTO for a consistent snapshot
    // that includes WAL contents, checkpoint temps before swap, and scrub
    // stale -wal/-shm sidecars whenever a DB file is replaced.
    final liveFile = File(dbPath);
    final backupPath = '$dbPath.pre-update';
    final tempPath = '$dbPath.updating';
    _deleteDbFiles(tempPath);
    _deleteDbFiles(backupPath);

    // Consistent snapshot of the open live DB (main + WAL).
    _vacuumInto(db, tempPath);

    var liveClosed = false;
    try {
      await CatalogSeeder.seedFile(tempPath, indexJson, loadState);
      // Validate the temp DB before swapping.
      final probe = AppDatabase.openFile(tempPath);
      try {
        if (probe.getMeta(CatalogSeeder.versionKey) != index.version) {
          throw StateError('Temp catalog version mismatch');
        }
        if (probe.getMeta('bulk_loading') == '1') {
          throw StateError('Temp catalog stuck in bulk_loading');
        }
        if (probe.frequencyCount() <= 0) {
          throw StateError('Temp catalog empty');
        }
        // Flush temp WAL so the main file alone is complete after close.
        probe.raw.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      } finally {
        probe.close();
      }
      _deleteSidecars(tempPath);

      // Checkpoint live before close so backup/rename doesn't depend on WAL.
      try {
        db.raw.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      } catch (_) {}
      db.close();
      liveClosed = true;
      _deleteSidecars(dbPath);

      if (liveFile.existsSync()) {
        liveFile.renameSync(backupPath);
      }
      File(tempPath).renameSync(dbPath);
      _deleteSidecars(dbPath);
      _deleteDbFiles(backupPath);
      if (onDbReopened != null) {
        await onDbReopened!(dbPath);
      }
    } catch (e) {
      // Restore live file if we already closed/swapped; otherwise leave live alone.
      if (liveClosed) {
        if (!liveFile.existsSync() && File(backupPath).existsSync()) {
          File(backupPath).renameSync(dbPath);
          _deleteSidecars(dbPath);
        }
        if (onDbReopened != null && dbPath.isNotEmpty) {
          try {
            await onDbReopened!(dbPath);
          } catch (_) {}
        }
      }
      _deleteDbFiles(tempPath);
      rethrow;
    }
  }

  /// SQLite-escaped VACUUM INTO snapshot of [source] into [destPath].
  static void _vacuumInto(AppDatabase source, String destPath) {
    final escaped = destPath.replaceAll("'", "''");
    source.raw.execute("VACUUM INTO '$escaped'");
  }

  static void _deleteSidecars(String dbPath) {
    for (final suffix in ['-wal', '-shm']) {
      final f = File('$dbPath$suffix');
      if (f.existsSync()) f.deleteSync();
    }
  }

  static void _deleteDbFiles(String dbPath) {
    final main = File(dbPath);
    if (main.existsSync()) main.deleteSync();
    _deleteSidecars(dbPath);
  }
}
