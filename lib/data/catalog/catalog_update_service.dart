import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../core/network/connectivity_probe.dart';
import '../../core/network/network_gate.dart';
import '../db/app_database.dart';
import 'bundled_catalog.dart';
import 'catalog_seeder.dart';
import 'state_pack_downloader.dart';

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
    this.updatedStates = const [],
  });

  final CatalogUpdateOutcome outcome;
  final String? remoteVersion;
  final String? localVersion;
  final String? message;
  final List<String> updatedStates;

  bool get didUpdate => outcome == CatalogUpdateOutcome.updated;
}

/// Preview returned by [CatalogUpdateService.inspectUpdate] so the UI can show
/// the real download size and trigger a metered-network warning before downloading.
class PendingCatalogUpdate {
  const PendingCatalogUpdate({
    required this.manifest,
    required this.statesToUpdate,
    required this.downloadBytes,
    required this.isUpToDate,
  });

  final CatalogManifest manifest;
  final List<String> statesToUpdate;
  final int downloadBytes;
  final bool isUpToDate;
}

/// Non-blocking, offline-first catalog freshness checker.
class CatalogUpdateService {
  CatalogUpdateService({
    required this.db,
    required this.networkGate,
    required this.rootDir,
    this.index,
    this.manifestUrl = defaultManifestUrl,
    this.httpClient,
    this.timeout = const Duration(seconds: 8),
    this.onDbReopened,
    this.trustedPackOrigins = const [defaultTrustedOrigin],
    this.trustedRedirectHosts = StatePackDownloader.defaultTrustedRedirectHosts,
    this.connectivityProbe = const PlatformConnectivityProbe(),
    this.autoUpdateMode = CatalogAutoUpdateMode.wifiOnly,
    this.onManifest,
  });

  static const defaultManifestUrl =
      'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/manifest.json';

  static const defaultTrustedOrigin =
      'https://github.com/luckystu28/radio-atlas/';

  static final RegExp sha256Pattern = RegExp(r'^[0-9a-fA-F]{64}$');

  final AppDatabase db;
  final NetworkGate networkGate;
  final Directory rootDir;
  final CatalogIndex? index;
  final String manifestUrl;
  final http.Client? httpClient;
  final Duration timeout;
  final FutureOr<AppDatabase> Function(String path)? onDbReopened;
  final List<String> trustedPackOrigins;
  final List<String> trustedRedirectHosts;
  final ConnectivityProbe connectivityProbe;
  final CatalogAutoUpdateMode autoUpdateMode;
  final void Function(CatalogManifest manifest)? onManifest;

  bool _inFlight = false;

  Directory get _stagingDir =>
      Directory(p.join(rootDir.path, 'catalog_update_staging'));

  String? get localVersion => db.getMeta(CatalogSeeder.versionKey);

  StatePackDownloader _buildDownloader() => StatePackDownloader(
    rootDir: rootDir,
    networkGate: networkGate,
    manifestUrl: manifestUrl,
    httpClient: httpClient,
    timeout: timeout,
    trustedPackOrigins: trustedPackOrigins,
    trustedRedirectHosts: trustedRedirectHosts,
  );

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

  /// Fetches the manifest and determines which loaded states need updating and
  /// the exact download size in bytes, without downloading any pack files yet.
  Future<PendingCatalogUpdate> inspectUpdate() async {
    networkGate.ensureOnline('catalog update check');
    final downloader = _buildDownloader();
    final manifest = await downloader.fetchManifest();
    onManifest?.call(manifest);
    final loaded = db.loadedStates();
    final local = localVersion;

    if (manifest.hasPerStatePacks && loaded.isNotEmpty) {
      final changed = <String>[];
      for (final code in loaded) {
        final remoteEntry = manifest.states[code];
        if (remoteEntry == null) continue;
        final storedSha = db.getMeta('state_sha_$code');
        final versionNewer = local == null || isNewer(manifest.version, local);
        final shaChanged =
            storedSha != null && storedSha.toLowerCase() != remoteEntry.sha256;
        if (versionNewer || shaChanged) {
          changed.add(code);
        }
      }
      if (changed.isEmpty) {
        return PendingCatalogUpdate(
          manifest: manifest,
          statesToUpdate: const [],
          downloadBytes: 0,
          isUpToDate: true,
        );
      }
      final bytes = await downloader.resolveDownloadSize(
        manifest,
        changed,
        fallbackIndex: index,
      );
      return PendingCatalogUpdate(
        manifest: manifest,
        statesToUpdate: changed,
        downloadBytes: bytes,
        isUpToDate: false,
      );
    }

    if (local != null && !isNewer(manifest.version, local)) {
      return PendingCatalogUpdate(
        manifest: manifest,
        statesToUpdate: const [],
        downloadBytes: 0,
        isUpToDate: true,
      );
    }

    final bytes = await downloader.resolveDownloadSize(
      manifest,
      loaded,
      fallbackIndex: index,
    );
    return PendingCatalogUpdate(
      manifest: manifest,
      statesToUpdate: loaded,
      downloadBytes: bytes,
      isUpToDate: false,
    );
  }

  Future<CatalogUpdateResult> checkInBackground({
    void Function(CatalogUpdateResult result)? onDone,
  }) async {
    try {
      final result = await checkAndApply(manual: false);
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

  Future<CatalogUpdateResult> checkAndApply({
    bool manual = false,
    CatalogManifest? prefetchedManifest,
    void Function(CatalogDownloadProgress progress)? onProgress,
  }) async {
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

    if (!manual) {
      final netStatus = await connectivityProbe.check();
      if (!CatalogDownloadPolicy.allowsBackgroundDownload(
        mode: autoUpdateMode,
        status: netStatus,
        strictOffline: networkGate.strictOffline,
      )) {
        final msg = autoUpdateMode == CatalogAutoUpdateMode.off
            ? 'Automatic catalog updates are off'
            : !netStatus.isOnline
            ? 'Skipped automatic update while offline'
            : 'Skipped automatic update on ${netStatus.label} (Wi-Fi only)';
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.skipped,
          localVersion: localVersion,
          message: msg,
        );
      }
    }

    _inFlight = true;
    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      networkGate.ensureOnline('catalog update check');
      final downloader = _buildDownloader();
      final CatalogManifest manifest;
      if (prefetchedManifest != null) {
        manifest = prefetchedManifest;
      } else {
        final raw = await _fetchManifest(client);
        if (raw == null) {
          return CatalogUpdateResult(
            outcome: CatalogUpdateOutcome.failedSilently,
            localVersion: localVersion,
            message: 'Manifest unreachable or invalid',
          );
        }
        manifest = CatalogManifest.fromJson(raw);
      }

      onManifest?.call(manifest);
      final remoteVersion = manifest.version;
      if (remoteVersion.isEmpty) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.failedSilently,
          localVersion: localVersion,
          message: 'Manifest missing catalog_version',
        );
      }

      final local = localVersion;
      final loaded = db.loadedStates();

      // Per-state update path: download and apply ONLY the user's loaded states.
      if (manifest.hasPerStatePacks && index != null && loaded.isNotEmpty) {
        final statesToUpdate = <String>[];
        for (final code in loaded) {
          final entry = manifest.states[code];
          if (entry == null) continue;
          final storedSha = db.getMeta('state_sha_$code');
          final versionNewer = local == null || isNewer(remoteVersion, local);
          final shaChanged =
              storedSha != null && storedSha.toLowerCase() != entry.sha256;
          if (versionNewer || shaChanged) {
            statesToUpdate.add(code);
          }
        }
        if (statesToUpdate.isEmpty) {
          return CatalogUpdateResult(
            outcome: CatalogUpdateOutcome.upToDate,
            remoteVersion: remoteVersion,
            localVersion: local,
            message: 'Catalog is up to date ($remoteVersion)',
          );
        }

        final files = await downloader.downloadStates(
          statesToUpdate,
          manifest: manifest,
          index: index,
          onProgress: onProgress,
        );
        await _applyPerStateUpdate(
          files: files,
          manifest: manifest,
          index: index!,
          states: statesToUpdate,
        );
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.updated,
          remoteVersion: remoteVersion,
          localVersion: local,
          updatedStates: statesToUpdate,
          message:
              'Updated ${statesToUpdate.length} ${statesToUpdate.length == 1 ? 'state' : 'states'} to $remoteVersion',
        );
      }

      // Legacy single-pack path (compat with 1.4.x manifests and inline test fixtures).
      if (local != null && !isNewer(remoteVersion, local)) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.upToDate,
          remoteVersion: remoteVersion,
          localVersion: local,
          message: 'Catalog is up to date ($remoteVersion)',
        );
      }

      final packUrl = manifest.packUrl;
      final expectedSha = manifest.packSha256;
      if (packUrl.isEmpty) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.failedSilently,
          remoteVersion: remoteVersion,
          localVersion: local,
          message: 'Manifest missing pack_url',
        );
      }
      if (!sha256Pattern.hasMatch(expectedSha)) {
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

      await _applyPack(packBytes, remoteVersion, manifest.raw, loaded);
      return CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.updated,
        remoteVersion: remoteVersion,
        localVersion: local,
        updatedStates: loaded,
        message: 'Updated catalog to $remoteVersion',
      );
    } on OfflineBlockedException {
      return CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.blockedOffline,
        localVersion: localVersion,
        message: 'Strict Offline Mode blocked catalog update',
      );
    } on CatalogIntegrityException catch (e) {
      return CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.failedSilently,
        localVersion: localVersion,
        message: e.message,
      );
    } catch (_) {
      return CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.failedSilently,
        localVersion: localVersion,
        message: 'Catalog update failed',
      );
    } finally {
      _inFlight = false;
      if (ownsClient) client.close();
    }
  }

  bool _isTrustedPackUrl(String url) {
    final downloader = _buildDownloader();
    return downloader.isTrustedOriginUrl(url);
  }

  bool _isTrustedRedirectTarget(String url) {
    final downloader = _buildDownloader();
    return downloader.isTrustedRedirectUrl(url);
  }

  Future<Map<String, dynamic>?> _fetchManifest(http.Client client) async {
    try {
      final response = await client
          .get(Uri.parse(manifestUrl))
          .timeout(timeout);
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
      final finalUrl = response.request?.url.toString() ?? url;
      if (!_isTrustedRedirectTarget(finalUrl)) {
        return null;
      }
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  /// Rejects absolute paths, drive prefixes, backslashes, and '..'.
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
    return p.posix.joinAll(
      parts.where((part) => part.isNotEmpty && part != '.'),
    );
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

  Future<void> _applyPerStateUpdate({
    required Map<String, File> files,
    required CatalogManifest manifest,
    required CatalogIndex index,
    required List<String> states,
  }) async {
    Future<Uint8List> loadState(String code) async {
      final f = files[code.toUpperCase()];
      if (f == null || !f.existsSync()) {
        throw StateError('Missing downloaded state pack for $code');
      }
      return f.readAsBytes();
    }

    final dbPath = db.path;
    if (dbPath == null) {
      await CatalogSeeder.replaceStatesInPlace(
        db,
        index,
        states,
        loadState,
        versionOverride: manifest.version,
      );
      for (final code in states) {
        final sha = manifest.states[code]?.sha256;
        if (sha != null && sha.isNotEmpty) {
          db.setMeta('state_sha_$code', sha);
        }
      }
      return;
    }

    final liveFile = File(dbPath);
    final backupPath = '$dbPath.pre-update';
    final tempPath = '$dbPath.updating';
    _deleteDbFiles(tempPath);
    _deleteDbFiles(backupPath);
    _vacuumInto(db, tempPath);

    var liveClosed = false;
    try {
      final tempDb = AppDatabase.openFile(tempPath);
      try {
        await CatalogSeeder.replaceStatesInPlace(
          tempDb,
          index,
          states,
          loadState,
          versionOverride: manifest.version,
        );
        for (final code in states) {
          final sha = manifest.states[code]?.sha256;
          if (sha != null && sha.isNotEmpty) {
            tempDb.setMeta('state_sha_$code', sha);
          }
        }
        if (tempDb.getMeta(CatalogSeeder.versionKey) != manifest.version) {
          throw StateError('Temp catalog version mismatch');
        }
        if (tempDb.frequencyCount() <= 0) {
          throw StateError('Temp catalog empty');
        }
        tempDb.raw.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      } finally {
        tempDb.close();
      }
      _deleteSidecars(tempPath);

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
    } catch (_) {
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

  Future<void> _applyPack(
    List<int> bytes,
    String remoteVersion,
    Map<String, dynamic> manifest,
    List<String> loadedStates,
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
    final parsedIndex = CatalogIndex.parse(indexJson);

    Future<Uint8List> loadState(String code) async =>
        File(p.join(_stagingDir.path, '$code.bin')).readAsBytesSync();

    // Refresh only currently-loaded states if subset is selected, else all.
    final onlyStates =
        loadedStates.isNotEmpty &&
            loadedStates.length < parsedIndex.states.length
        ? loadedStates
        : null;

    final dbPath = db.path;
    if (dbPath == null) {
      await CatalogSeeder.seed(
        db,
        parsedIndex,
        loadState,
        onlyStates: onlyStates,
      );
      return;
    }

    final liveFile = File(dbPath);
    final backupPath = '$dbPath.pre-update';
    final tempPath = '$dbPath.updating';
    _deleteDbFiles(tempPath);
    _deleteDbFiles(backupPath);

    _vacuumInto(db, tempPath);

    var liveClosed = false;
    try {
      if (onlyStates != null) {
        final tempDb = AppDatabase.openFile(tempPath);
        try {
          await CatalogSeeder.replaceStatesInPlace(
            tempDb,
            parsedIndex,
            onlyStates,
            loadState,
            versionOverride: parsedIndex.version,
          );
          tempDb.raw.execute('PRAGMA wal_checkpoint(TRUNCATE)');
        } finally {
          tempDb.close();
        }
      } else {
        await CatalogSeeder.seedFile(tempPath, indexJson, loadState);
      }
      final probe = AppDatabase.openFile(tempPath);
      try {
        if (probe.getMeta(CatalogSeeder.versionKey) != parsedIndex.version) {
          throw StateError('Temp catalog version mismatch');
        }
        if (probe.getMeta('bulk_loading') == '1') {
          throw StateError('Temp catalog stuck in bulk_loading');
        }
        if (probe.frequencyCount() <= 0) {
          throw StateError('Temp catalog empty');
        }
        probe.raw.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      } finally {
        probe.close();
      }
      _deleteSidecars(tempPath);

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
      if (f.existsSync()) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
  }

  static void _deleteDbFiles(String dbPath) {
    final f = File(dbPath);
    if (f.existsSync()) {
      try {
        f.deleteSync();
      } catch (_) {}
    }
    _deleteSidecars(dbPath);
  }
}
