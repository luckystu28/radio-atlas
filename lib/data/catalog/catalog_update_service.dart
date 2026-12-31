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
import 'catalog_background.dart';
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
    this.timeout = const Duration(seconds: 30),
    this.connectTimeout = const Duration(seconds: 30),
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

  /// Maximum time without receiving any response bytes.
  final Duration timeout;

  /// Maximum time to connect and receive response headers.
  final Duration connectTimeout;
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
    connectTimeout: connectTimeout,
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

    final bytes = loaded.isEmpty && _hasNationwideAssets(manifest)
        ? manifest.catalogJson!.size + manifest.usPack!.size
        : await downloader.resolveDownloadSize(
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
        message: 'Updates are off in Strict Offline Mode',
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
    _updateProgress = onProgress;
    final client = httpClient ?? _buildDownloader().createHttpClient();
    final ownsClient = httpClient == null;
    try {
      networkGate.ensureOnline('catalog update check');
      final downloader = _buildDownloader();
      final CatalogManifest manifest;
      if (prefetchedManifest != null) {
        manifest = prefetchedManifest;
      } else {
        final fetch = await _fetchManifest(client);
        if (fetch.notFound) {
          // No published catalog manifest (for example the catalog-latest
          // release does not exist yet): nothing newer is available.
          final local = localVersion;
          final suffix = (local == null || local.isEmpty) ? '' : ' (v$local)';
          return CatalogUpdateResult(
            outcome: CatalogUpdateOutcome.upToDate,
            localVersion: local,
            message: 'No newer catalog available — you’re up to date$suffix',
          );
        }
        final raw = fetch.manifest;
        if (raw == null) {
          return CatalogUpdateResult(
            outcome: CatalogUpdateOutcome.failedSilently,
            localVersion: localVersion,
            message: fetch.error ?? 'Manifest unreachable or invalid',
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

      // Nationwide-only users download just the index and nationwide data.
      if (loaded.isEmpty &&
          _hasNationwideAssets(manifest) &&
          (local == null || isNewer(remoteVersion, local))) {
        networkGate.ensureOnline('catalog pack download');
        final downloaded = <String, List<int>>{};
        for (final item in {
          'catalog.json': manifest.catalogJson!,
          'US.bin': manifest.usPack!,
        }.entries) {
          final entry = item.value;
          if (!sha256Pattern.hasMatch(entry.sha256)) {
            throw CatalogIntegrityException(
              'Manifest missing or invalid sha256 for ${item.key}',
            );
          }
          if (!_isTrustedPackUrl(entry.url)) {
            throw CatalogIntegrityException('Untrusted URL for ${item.key}');
          }
          final data = await _downloadBytes(client, entry.url);
          if (data == null) {
            return CatalogUpdateResult(
              outcome: CatalogUpdateOutcome.failedSilently,
              remoteVersion: remoteVersion,
              localVersion: local,
              message: 'Pack download failed',
            );
          }
          if (sha256.convert(data).toString() != entry.sha256.toLowerCase() ||
              (entry.size > 0 && data.length != entry.size)) {
            throw CatalogIntegrityException(
              'Checksum or size mismatch for ${item.key}',
            );
          }
          downloaded[item.key] = data;
        }
        await _applyPack(
          const [],
          remoteVersion,
          const {},
          const [],
          separateFiles: downloaded,
        );
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.updated,
          remoteVersion: remoteVersion,
          localVersion: local,
          message: 'Updated catalog to $remoteVersion',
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
      _updateProgress = null;
      if (ownsClient) client.close();
    }
  }

  static bool _hasNationwideAssets(CatalogManifest manifest) =>
      manifest.catalogJson != null &&
      manifest.usPack != null &&
      manifest.raw['files'] is! Map;

  bool _isTrustedPackUrl(String url) {
    final downloader = _buildDownloader();
    return downloader.isTrustedOriginUrl(url);
  }

  Future<({Map<String, dynamic>? manifest, bool notFound, String? error})>
  _fetchManifest(http.Client client) async {
    try {
      final result = await _buildDownloader().fetchVerifiedStatus(
        client,
        manifestUrl,
      );
      if (result.statusCode == 404) {
        return (manifest: null, notFound: true, error: null);
      }
      final bytes = result.bytes;
      if (bytes == null) {
        return (
          manifest: null,
          notFound: false,
          error: 'Update check failed (HTTP ${result.statusCode})',
        );
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) {
        return (
          manifest: null,
          notFound: false,
          error: 'Invalid catalog manifest',
        );
      }
      return (
        manifest: Map<String, dynamic>.from(decoded),
        notFound: false,
        error: null,
      );
    } on TimeoutException {
      return (manifest: null, notFound: false, error: 'Update check timed out');
    } on CatalogDownloadException {
      // Verification failure (untrusted URL, blocked or unsafe redirect).
      return (
        manifest: null,
        notFound: false,
        error: 'Manifest unreachable or invalid',
      );
    } on CatalogIntegrityException {
      return (
        manifest: null,
        notFound: false,
        error: 'Manifest unreachable or invalid',
      );
    } catch (_) {
      return (
        manifest: null,
        notFound: false,
        error: 'Network error checking for catalog updates',
      );
    }
  }

  Future<List<int>?> _downloadBytes(http.Client client, String url) async {
    try {
      if (!_isTrustedPackUrl(url)) return null;
      return await _buildDownloader().fetchVerifiedBytes(client, url);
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

    var liveClosed = false;
    try {
      await CatalogBackground.replace(
        sourcePath: dbPath,
        path: tempPath,
        index: index,
        states: states,
        statePaths: {
          for (final entry in files.entries)
            entry.key.toUpperCase(): entry.value.path,
        },
        version: manifest.version,
        hashes: {
          for (final code in states)
            if (manifest.states[code]?.sha256 case final String sha
                when sha.isNotEmpty)
              code: sha,
        },
        onProgress: _installProgress(states),
      );
      _deleteSidecars(tempPath);

      try {
        await CatalogBackground.checkpoint(dbPath);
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
    List<String> loadedStates, {
    Map<String, List<int>>? separateFiles,
  }) async {
    if (_stagingDir.existsSync()) {
      _stagingDir.deleteSync(recursive: true);
    }
    _stagingDir.createSync(recursive: true);

    // Never install a state that the user did not choose or has since removed.
    final current = db.loadedStates().toSet();
    final selected = loadedStates
        .map(normalizeStateCode)
        .where((code) => code != nationwideState && current.contains(code))
        .toList();
    final wanted = <String>{
      'catalog.json',
      'US.bin',
      for (final code in selected) '$code.bin',
    };

    final inline = manifest['files'];
    if (separateFiles != null) {
      for (final entry in separateFiles.entries) {
        if (!wanted.contains(entry.key)) continue;
        await _safeStagingFile(entry.key).writeAsBytes(entry.value);
      }
    } else if (inline is Map) {
      for (final entry in inline.entries) {
        final name = entry.key.toString();
        final content = entry.value;
        final dest = _safeStagingFile(name);
        if (!wanted.contains(safeRelativePath(name))) continue;
        if (content is String) {
          if (safeRelativePath(name).endsWith('.json')) {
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
        if (!wanted.contains(safeRelativePath(file.name))) continue;
        if (file.isSymbolicLink) {
          throw CatalogIntegrityException(
            'Catalog pack contains an invalid ${file.name}',
          );
        }
        await dest.writeAsBytes(file.content as List<int>);
      }
    }

    final indexFile = File(p.join(_stagingDir.path, 'catalog.json'));
    if (!indexFile.existsSync()) {
      throw StateError('Staging pack missing catalog.json');
    }
    final indexJson = await indexFile.readAsString();
    final parsedIndex = CatalogIndex.parse(indexJson);

    Future<Uint8List> loadState(String code) async {
      final safeCode = normalizeStateCode(code);
      return File(p.join(_stagingDir.path, '$safeCode.bin')).readAsBytesSync();
    }

    Future<void> applySelected(AppDatabase target) async {
      // Decode nationwide data before changing the database.
      final us = File(p.join(_stagingDir.path, 'US.bin'));
      StatePackReader? usReader;
      if (us.existsSync()) {
        usReader = StatePackReader(
          await us.readAsBytes(),
          stateCode: nationwideState,
          counties: parsedIndex.packOrder(nationwideState),
          services: parsedIndex.services,
          sources: parsedIndex.sources,
        );
      }
      final usRows = CatalogBackground.readNationwide(target, usReader);
      await CatalogSeeder.replaceStatesInPlace(
        target,
        parsedIndex,
        selected,
        loadState,
        versionOverride: parsedIndex.version,
      );
      target.saveUpdatedCatalogIndex(
        indexJson,
        nationwide: usReader == null ? null : usRows,
      );
    }

    final dbPath = db.path;
    if (dbPath == null) {
      await applySelected(db);
      return;
    }

    final liveFile = File(dbPath);
    final backupPath = '$dbPath.pre-update';
    final tempPath = '$dbPath.updating';
    _deleteDbFiles(tempPath);
    _deleteDbFiles(backupPath);

    var liveClosed = false;
    try {
      await CatalogBackground.replace(
        sourcePath: dbPath,
        path: tempPath,
        index: parsedIndex,
        states: selected,
        statePaths: {
          for (final code in selected)
            code: p.join(_stagingDir.path, '$code.bin'),
        },
        version: parsedIndex.version,
        indexJson: indexJson,
        nationwidePath: p.join(_stagingDir.path, 'US.bin'),
        onProgress: _installProgress(selected),
      );
      _deleteSidecars(tempPath);

      try {
        await CatalogBackground.checkpoint(dbPath);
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

  // Set only for the duration of one update check.
  void Function(CatalogDownloadProgress progress)? _updateProgress;

  BackgroundProgress _installProgress(List<String> states) =>
      (progress, isolateName) {
        _updateProgress?.call(
          CatalogDownloadProgress(
            stateCode: '',
            stateName: '',
            completedStates: 0,
            totalStates: states.length,
            stateFraction: progress.fraction,
            overallFraction: progress.fraction,
            receivedBytes: 0,
            totalBytes: 0,
            message: progress.message,
          ),
        );
      };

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
