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
  /// Local catalog is already current (or remote is older / same).
  upToDate,

  /// A newer snapshot was downloaded and applied successfully.
  updated,

  /// Strict Offline Mode is enabled — no network call was made.
  blockedOffline,

  /// Network unreachable, 404, invalid JSON, bad checksum, etc.
  /// Failures are silent: callers should not surface a modal.
  failedSilently,

  /// Check was skipped (already in progress / disabled).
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
///
/// Checks a configurable static manifest.json URL when online, downloads a
/// newer catalog pack into a staging directory, verifies its SHA-256, and
/// applies it via [CatalogSeeder] (which preserves favorites & imported rows).
/// All network activity is gated by [NetworkGate] — Strict Offline Mode never
/// makes an outbound HTTP call.
class CatalogUpdateService {
  CatalogUpdateService({
    required this.db,
    required this.networkGate,
    required this.rootDir,
    this.manifestUrl = defaultManifestUrl,
    this.httpClient,
    this.timeout = const Duration(seconds: 8),
    this.onDbReopened,
  });

  /// Default GitHub Pages / Releases manifest for luckystu28/radio-atlas.
  static const defaultManifestUrl =
      'https://luckystu28.github.io/radio-atlas/catalog/manifest.json';

  final AppDatabase db;
  final NetworkGate networkGate;
  final Directory rootDir;
  final String manifestUrl;
  final http.Client? httpClient;
  final Duration timeout;

  /// Called after a file-backed DB is closed and re-seeded so the host can
  /// reopen it (AppServices / AppController).
  final FutureOr<AppDatabase> Function(String path)? onDbReopened;

  bool _inFlight = false;

  Directory get _stagingDir =>
      Directory(p.join(rootDir.path, 'catalog_update_staging'));

  /// Local installed catalog version (from SQLite meta), or null if unset.
  String? get localVersion => db.getMeta(CatalogSeeder.versionKey);

  /// Returns true when [remote] is strictly newer than [local] using
  /// dotted/date-style numeric comparison (`2026.12.29` > `2026.12.20`).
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

  /// Fire-and-forget check suitable for app launch. Never throws into the UI.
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

  /// Check the remote manifest and, when newer, download + apply the pack.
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
      final expectedSha = (manifest['sha256'] as String?)?.toLowerCase();
      if (packUrl == null || packUrl.isEmpty) {
        return CatalogUpdateResult(
          outcome: CatalogUpdateOutcome.failedSilently,
          remoteVersion: remoteVersion,
          localVersion: local,
          message: 'Manifest missing pack_url',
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

      if (expectedSha != null && expectedSha.isNotEmpty) {
        final actual = sha256.convert(packBytes).toString();
        if (actual != expectedSha) {
          return CatalogUpdateResult(
            outcome: CatalogUpdateOutcome.failedSilently,
            remoteVersion: remoteVersion,
            localVersion: local,
            message: 'SHA-256 mismatch',
          );
        }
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
      final response = await client.get(Uri.parse(url)).timeout(timeout);
      if (response.statusCode != 200) return null;
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  /// Unpacks a zip (or inline test `files` map) into staging, then seeds via
  /// [CatalogSeeder] so favorites & imports survive.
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
        final dest = File(p.join(_stagingDir.path, name));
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
        final out = File(p.join(_stagingDir.path, file.name));
        out.parent.createSync(recursive: true);
        await out.writeAsBytes(file.content as List<int>);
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
      await CatalogSeeder.seed(db, index, loadState);
      return;
    }

    // File-backed: close, reseed on disk, reopen.
    db.close();
    await CatalogSeeder.seedFile(dbPath, indexJson, loadState);
    if (onDbReopened != null) {
      await onDbReopened!(dbPath);
    }
  }
}
