import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;

import '../../core/network/app_user_agent.dart';
import '../../core/network/network_gate.dart';
import 'bundled_catalog.dart';
import 'catalog_update_service.dart';

/// Metadata for one downloadable file in manifest.json.
class RemotePackEntry {
  const RemotePackEntry({
    required this.file,
    required this.url,
    required this.sha256,
    required this.size,
    this.count,
    this.version,
  });

  factory RemotePackEntry.fromJson(Map<String, dynamic> json) {
    return RemotePackEntry(
      file: json['file'] as String? ?? '',
      url: json['url'] as String? ?? '',
      sha256: (json['sha256'] as String? ?? '').toLowerCase(),
      size:
          (json['size'] as num?)?.toInt() ??
          (json['bytes'] as num?)?.toInt() ??
          0,
      count: (json['count'] as num?)?.toInt(),
      version: json['version'] as String?,
    );
  }

  final String file;
  final String url;
  final String sha256;
  final int size;
  final int? count;
  final String? version;
}

/// Parsed manifest.json supporting both per-state assets and legacy single-pack zip.
class CatalogManifest {
  const CatalogManifest({
    required this.version,
    required this.packUrl,
    required this.packSha256,
    this.packSize,
    this.publishedAt,
    this.catalogJson,
    this.usPack,
    this.states = const {},
    this.raw = const {},
  });

  factory CatalogManifest.fromJson(Map<String, dynamic> map) {
    final version =
        map['catalog_version'] as String? ?? map['version'] as String? ?? '';
    final statesRaw = map['states'];
    final states = <String, RemotePackEntry>{};
    if (statesRaw is Map) {
      for (final entry in statesRaw.entries) {
        final key = entry.key;
        if (key is! String || !isValidStateCode(key)) continue;
        if (entry.value is Map) {
          states[key] = RemotePackEntry.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }
    RemotePackEntry? parseOpt(Object? raw) => raw is Map
        ? RemotePackEntry.fromJson(Map<String, dynamic>.from(raw))
        : null;
    return CatalogManifest(
      version: version,
      packUrl: map['pack_url'] as String? ?? map['url'] as String? ?? '',
      packSha256: (map['sha256'] as String? ?? '').toLowerCase(),
      packSize:
          (map['pack_size'] as num?)?.toInt() ??
          (map['pack_bytes'] as num?)?.toInt(),
      publishedAt: map['published_at'] as String?,
      catalogJson: parseOpt(map['catalog_json']),
      usPack: parseOpt(map['us']),
      states: states,
      raw: map,
    );
  }

  final String version;
  final String packUrl;
  final String packSha256;
  final int? packSize;
  final String? publishedAt;
  final RemotePackEntry? catalogJson;
  final RemotePackEntry? usPack;
  final Map<String, RemotePackEntry> states;
  final Map<String, dynamic> raw;

  bool get hasPerStatePacks => states.isNotEmpty;

  bool hasAllStates(Iterable<String> codes) =>
      hasPerStatePacks &&
      codes.every(
        (c) =>
            isValidStateCode(c.toUpperCase()) &&
            states.containsKey(c.toUpperCase()),
      );

  /// Exact manifest download size in bytes for [stateCodes], or null if legacy
  /// pack size was not included in the manifest.
  int? downloadSizeFor(Iterable<String> stateCodes) {
    final normalized = stateCodes.map((c) => c.toUpperCase()).toSet();
    if (hasAllStates(normalized)) {
      var sum = 0;
      for (final code in normalized) {
        sum += states[code]!.size;
      }
      return sum;
    }
    return packSize;
  }
}

class CatalogDownloadProgress {
  const CatalogDownloadProgress({
    required this.stateCode,
    required this.stateName,
    required this.completedStates,
    required this.totalStates,
    required this.stateFraction,
    required this.overallFraction,
    required this.receivedBytes,
    required this.totalBytes,
    required this.message,
  });

  final String stateCode;
  final String stateName;
  final int completedStates;
  final int totalStates;
  final double stateFraction;
  final double overallFraction;
  final int receivedBytes;
  final int totalBytes;
  final String message;
}

class CatalogIntegrityException implements Exception {
  CatalogIntegrityException(this.message);
  final String message;
  @override
  String toString() => 'CatalogIntegrityException: $message';
}

class CatalogDownloadException implements Exception {
  CatalogDownloadException(this.message);
  final String message;
  @override
  String toString() => 'CatalogDownloadException: $message';
}

/// Resumable, SHA-256-verified downloader for per-state catalog packs with
/// graceful fallback to the legacy full-catalog zip when the manifest lacks
/// per-state entries.
class StatePackDownloader {
  StatePackDownloader({
    required this.rootDir,
    required this.networkGate,
    this.manifestUrl = CatalogUpdateService.defaultManifestUrl,
    this.httpClient,
    this.timeout = const Duration(seconds: 30),
    this.connectTimeout = const Duration(seconds: 30),
    this.trustedPackOrigins = const [CatalogUpdateService.defaultTrustedOrigin],
    this.trustedRedirectHosts = defaultTrustedRedirectHosts,
  });

  static const List<String> defaultTrustedRedirectHosts = [
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'github-releases.githubusercontent.com',
  ];

  final Directory rootDir;
  final NetworkGate networkGate;
  final String manifestUrl;
  final http.Client? httpClient;

  /// Maximum time without receiving any response bytes.
  final Duration timeout;

  /// Maximum time to connect and receive response headers.
  final Duration connectTimeout;
  final List<String> trustedPackOrigins;
  final List<String> trustedRedirectHosts;

  /// Most recent manifest already fetched; reading it makes no network request.
  CatalogManifest? lastManifest;

  Directory get stagingDir =>
      Directory(p.join(rootDir.path, 'catalog_downloads'));

  Directory get cacheDir => Directory(p.join(rootDir.path, 'catalog_cache'));

  File cachedStateFile(String stateCode) {
    final code = normalizeStateCode(stateCode);
    return File(p.join(cacheDir.path, 'state-$code.bin'));
  }

  File _cachedVersionFile(String stateCode) {
    final code = normalizeStateCode(stateCode);
    return File(p.join(cacheDir.path, 'state-$code.version'));
  }

  /// Catalog version recorded when this cached state was downloaded.
  String? cachedStateVersion(String stateCode) {
    try {
      final file = _cachedVersionFile(stateCode);
      if (!file.existsSync()) return null;
      final version = file.readAsStringSync().trim();
      return version.isEmpty ? null : version;
    } on FileSystemException {
      return null;
    }
  }

  void _writeCachedVersion(String stateCode, String version) {
    try {
      final file = _cachedVersionFile(stateCode);
      if (version.isEmpty) {
        if (file.existsSync()) file.deleteSync();
      } else {
        file.writeAsStringSync(version, flush: true);
      }
    } on FileSystemException {
      // Version metadata is informational; keep the verified download usable.
    }
  }

  /// Creates a client whose underlying connections honor [connectTimeout].
  http.Client createHttpClient() =>
      IOClient(HttpClient()..connectionTimeout = connectTimeout);

  static bool _isLoopbackHost(String host) =>
      host == '127.0.0.1' || host == 'localhost' || host == '::1';

  /// Local mock servers are allowed only when explicitly configured as origins.
  bool _isConfiguredLoopback(Uri uri) {
    if (!_isLoopbackHost(uri.host)) return false;
    for (final origin in trustedPackOrigins) {
      final o = Uri.tryParse(origin);
      if (o != null &&
          o.scheme == uri.scheme &&
          o.host == uri.host &&
          o.port == uri.port) {
        return true;
      }
    }
    return false;
  }

  /// Inspect raw text before Uri parsing normalizes away dot segments or ports.
  bool _isSafeUrl(String raw, {Uri? base}) {
    if (raw.isEmpty) return false;
    for (final c in raw.codeUnits) {
      if (c <= 0x20 || c == 0x7f || c == 0x5c) return false;
    }
    var end = raw.length;
    for (var i = 0; i < raw.length; i++) {
      if (raw[i] == '?' || raw[i] == '#') {
        end = i;
        break;
      }
    }
    final main = raw.substring(0, end);
    final match = RegExp(r'^(?:([a-zA-Z][a-zA-Z0-9+.-]*):)?//([^/]*)(/.*)?$')
        .firstMatch(main);
    var path = main;
    Uri? resolved;
    try {
      resolved = base == null ? Uri.tryParse(raw) : base.resolve(raw);
    } catch (_) {
      return false;
    }
    if (resolved == null || resolved.host.isEmpty) return false;
    if (resolved.userInfo.isNotEmpty) return false;

    if (match != null) {
      final authority = match.group(2)!;
      path = match.group(3) ?? '';
      if (authority.contains('@') || authority.toLowerCase().contains('%40')) {
        return false;
      }
      String? port;
      if (authority.startsWith('[')) {
        final close = authority.indexOf(']');
        if (close < 0) return false;
        final rest = authority.substring(close + 1);
        if (rest.isNotEmpty) {
          if (!rest.startsWith(':')) return false;
          port = rest.substring(1);
        }
      } else {
        final colon = authority.indexOf(':');
        if (colon >= 0) port = authority.substring(colon + 1);
      }
      if (!_isConfiguredLoopback(resolved)) {
        if (resolved.scheme != 'https') return false;
        if (port != null && port != '443') return false;
        if (resolved.port != 443) return false;
      }
    } else {
      if (base == null) return false;
      if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(main)) return false;
    }

    var decoded = path;
    for (var round = 0; round < 8; round++) {
      if (decoded.split(RegExp(r'[/\\]')).any((segment) => segment == '..')) {
        return false;
      }
      final next = decoded.replaceAllMapped(RegExp(r'%([0-9a-fA-F]{2})'), (m) {
        final value = int.parse(m.group(1)!, radix: 16);
        return value < 128 ? String.fromCharCode(value) : m.group(0)!;
      });
      if (next == decoded) return true;
      decoded = next;
    }
    return false;
  }

  /// Checks whether [url] starts on one of [trustedPackOrigins].
  bool isTrustedOriginUrl(String url) {
    if (!_isSafeUrl(url)) return false;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return false;
    for (final origin in trustedPackOrigins) {
      final o = Uri.tryParse(origin);
      if (o == null) continue;
      final originPath = o.path.isEmpty ? '/' : o.path;
      if (uri.scheme == o.scheme &&
          uri.host.toLowerCase() == o.host.toLowerCase() &&
          uri.port == o.port &&
          uri.path.startsWith(originPath)) {
        if (o.scheme != 'https' && !_isConfiguredLoopback(uri)) return false;
        return true;
      }
    }
    return false;
  }

  /// Checks whether a redirect target [url] from a trusted start URL is allowed.
  bool isTrustedRedirectUrl(String url) {
    if (!_isSafeUrl(url)) return false;
    if (isTrustedOriginUrl(url)) return true;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return false;
    final host = uri.host.toLowerCase();
    return trustedRedirectHosts.any((h) => host == h || host.endsWith('.$h'));
  }

  static Future<void> _discardResponse(http.StreamedResponse response) async {
    try {
      final subscription = response.stream.listen(
        (_) {},
        onError: (Object _) {},
      );
      await subscription.cancel().timeout(
        const Duration(seconds: 5),
        onTimeout: () {},
      );
    } catch (_) {
      // The discarded response body is no longer needed.
    }
  }

  /// Sends an HTTP request following up to 5 redirects while verifying every hop.
  Future<http.StreamedResponse> _sendVerified(
    http.Client client,
    String method,
    String startUrl, {
    Map<String, String> headers = const {},
  }) async {
    if (!isTrustedOriginUrl(startUrl)) {
      throw CatalogDownloadException('Untrusted download URL: $startUrl');
    }
    var current = Uri.parse(startUrl);
    for (var hop = 0; hop <= 5; hop++) {
      networkGate.ensureOnline('catalog download');
      final agent = await AppUserAgent.get();
      if (networkGate.strictOffline) networkGate.ensureOnline('catalog download');
      final abort = Completer<void>();
      final req =
          http.AbortableRequest(method, current, abortTrigger: abort.future)
            ..followRedirects = false
            ..headers.addAll(headers)
            ..headers['User-Agent'] = agent;
      final http.StreamedResponse streamed;
      try {
        streamed = await client.send(req).timeout(connectTimeout);
      } on TimeoutException {
        abort.complete();
        rethrow;
      }
      if (streamed.isRedirect ||
          (streamed.statusCode >= 300 && streamed.statusCode < 400)) {
        final loc = streamed.headers['location'];
        await _discardResponse(streamed);
        if (loc == null || loc.isEmpty) {
          throw CatalogDownloadException('Redirect missing Location header');
        }
        if (!_isSafeUrl(loc, base: current)) {
          throw CatalogDownloadException('Blocked unsafe redirect URL');
        }
        final next = current.resolve(loc);
        if (!isTrustedRedirectUrl(next.toString())) {
          throw CatalogDownloadException(
            'Blocked redirect to untrusted host: ${next.host}',
          );
        }
        current = next;
        continue;
      }
      return streamed;
    }
    throw CatalogDownloadException('Too many redirects for $startUrl');
  }

  /// Downloads a complete response into memory through the verified redirect
  /// loop. Returns null for non-200 responses.
  Future<Uint8List?> fetchVerifiedBytes(http.Client client, String url) async {
    final result = await fetchVerifiedStatus(client, url);
    return result.statusCode == 200 ? result.bytes : null;
  }

  /// Like [fetchVerifiedBytes], but also reports the final HTTP status so a
  /// missing manifest (404) can be told apart from other failures.
  Future<({int statusCode, Uint8List? bytes})> fetchVerifiedStatus(
    http.Client client,
    String url,
  ) async {
    final response = await _sendVerified(client, 'GET', url);
    if (response.statusCode != 200) {
      await _discardResponse(response);
      return (statusCode: response.statusCode, bytes: null);
    }
    return (statusCode: 200, bytes: await _collectBytes(response));
  }

  /// Collects a response, resetting the idle timer whenever bytes arrive.
  Future<Uint8List> _collectBytes(http.StreamedResponse response) {
    final builder = BytesBuilder(copy: false);
    final done = Completer<Uint8List>();
    late StreamSubscription<List<int>> subscription;
    Timer? timer;

    void reset() {
      timer?.cancel();
      timer = Timer(timeout, () {
        if (done.isCompleted) return;
        done.completeError(TimeoutException('Download stalled', timeout));
        unawaited(subscription.cancel());
      });
    }

    subscription = response.stream.listen(
      (chunk) {
        if (done.isCompleted) return;
        if (chunk.isNotEmpty) {
          builder.add(chunk);
          reset();
        }
      },
      onError: (Object error, StackTrace stack) {
        timer?.cancel();
        if (!done.isCompleted) done.completeError(error, stack);
      },
      onDone: () {
        timer?.cancel();
        if (!done.isCompleted) done.complete(builder.takeBytes());
      },
      cancelOnError: true,
    );
    reset();
    return done.future;
  }

  Future<CatalogManifest> fetchManifest() async {
    networkGate.ensureOnline('catalog manifest fetch');
    final client = httpClient ?? createHttpClient();
    final owns = httpClient == null;
    try {
      final response = await _sendVerified(client, 'GET', manifestUrl);
      if (response.statusCode != 200) {
        await _discardResponse(response);
        throw CatalogDownloadException('Manifest HTTP ${response.statusCode}');
      }
      final bytes = await _collectBytes(response);
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) {
        throw CatalogDownloadException('Manifest is not a JSON object');
      }
      final manifest = CatalogManifest.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      if (manifest.version.isEmpty) {
        throw CatalogDownloadException('Manifest missing catalog_version');
      }
      lastManifest = manifest;
      return manifest;
    } finally {
      if (owns) client.close();
    }
  }

  /// Resolves the real download size in bytes for [stateCodes] from [manifest],
  /// using a HEAD request on pack_url if the manifest is legacy without pack_size.
  Future<int> resolveDownloadSize(
    CatalogManifest manifest,
    List<String> stateCodes, {
    CatalogIndex? fallbackIndex,
  }) async {
    final fromManifest = manifest.downloadSizeFor(stateCodes);
    if (fromManifest != null && fromManifest > 0) return fromManifest;
    if (manifest.packUrl.isNotEmpty && isTrustedOriginUrl(manifest.packUrl)) {
      final client = httpClient ?? createHttpClient();
      final owns = httpClient == null;
      try {
        final head = await _sendVerified(client, 'HEAD', manifest.packUrl);
        await _discardResponse(head);
        final len =
            head.contentLength ??
            int.tryParse(head.headers['content-length'] ?? '');
        if (len != null && len > 0) return len;
      } catch (_) {
        // Fall through to index estimate.
      } finally {
        if (owns) client.close();
      }
    }
    if (fallbackIndex != null) {
      if (manifest.hasPerStatePacks) {
        return fallbackIndex.estimatedDownloadBytes(stateCodes);
      }
      return fallbackIndex.estimatedDownloadBytes(
        fallbackIndex.states.map((s) => s.code),
      );
    }
    return 0;
  }

  /// Resumable download of one file into stagingDir/safeFileName.part,
  /// verified by SHA-256 before moving to [destination].
  Future<File> downloadFileResumable({
    required http.Client client,
    required String url,
    required String expectedSha256,
    required String stagingFileName,
    required File destination,
    int? expectedBytes,
    void Function(int received, int total)? onBytes,
  }) async {
    if (!CatalogUpdateService.sha256Pattern.hasMatch(expectedSha256)) {
      throw CatalogIntegrityException('Invalid expected SHA-256');
    }
    if (stagingFileName != 'catalog-pack.zip' &&
        !(stagingFileName.length == 12 &&
            RegExp(r'^state-[A-Z]{2}\.bin$').hasMatch(stagingFileName))) {
      throw CatalogDownloadException('Unsafe staging file name');
    }
    final safeName = stagingFileName;
    stagingDir.createSync(recursive: true);
    destination.parent.createSync(recursive: true);
    final partFile = File(p.join(stagingDir.path, '$safeName.part'));

    var existing = partFile.existsSync() ? partFile.lengthSync() : 0;
    if (expectedBytes != null &&
        expectedBytes > 0 &&
        existing > expectedBytes) {
      partFile.deleteSync();
      existing = 0;
    }

    if (expectedBytes != null &&
        expectedBytes > 0 &&
        existing == expectedBytes) {
      final digest = await _sha256File(partFile);
      if (digest == expectedSha256.toLowerCase()) {
        onBytes?.call(existing, expectedBytes);
        return _promotePart(partFile, destination);
      }
      partFile.deleteSync();
      existing = 0;
    }

    Future<void> performRequest(int offset, {bool restarted = false}) async {
      final headers = <String, String>{};
      if (offset > 0) headers['Range'] = 'bytes=$offset-';
      final response = await _sendVerified(
        client,
        'GET',
        url,
        headers: headers,
      );

      if (response.statusCode == 416 && offset > 0) {
        await _discardResponse(response);
        final digest = await _sha256File(partFile);
        if (digest == expectedSha256.toLowerCase()) {
          final len = partFile.lengthSync();
          onBytes?.call(len, expectedBytes ?? len);
          return;
        }
        if (partFile.existsSync()) partFile.deleteSync();
        await performRequest(0, restarted: true);
        return;
      }

      if (response.statusCode != 200 && response.statusCode != 206) {
        await _discardResponse(response);
        throw CatalogDownloadException(
          'HTTP ${response.statusCode} for $safeName',
        );
      }

      if (response.statusCode == 206 &&
          !_validContentRange(response, offset, expectedBytes)) {
        await _discardResponse(response);
        if (partFile.existsSync()) partFile.deleteSync();
        if (restarted) {
          throw CatalogDownloadException('Invalid Content-Range for $safeName');
        }
        await performRequest(0, restarted: true);
        return;
      }

      final append = response.statusCode == 206 && offset > 0;
      var received = append ? offset : 0;
      final respLen = response.contentLength;
      final total = expectedBytes != null && expectedBytes > 0
          ? expectedBytes
          : (respLen != null && respLen > 0 ? received + respLen : 0);

      final raf = partFile.openSync(
        mode: append ? FileMode.append : FileMode.write,
      );
      try {
        await for (final chunk in response.stream.timeout(timeout)) {
          raf.writeFromSync(chunk);
          received += chunk.length;
          onBytes?.call(received, total > 0 ? total : received);
        }
        raf.flushSync();
      } finally {
        raf.closeSync();
      }
    }

    await performRequest(existing);

    final actualSha = await _sha256File(partFile);
    if (actualSha != expectedSha256.toLowerCase()) {
      if (partFile.existsSync()) partFile.deleteSync();
      throw CatalogIntegrityException(
        'SHA-256 mismatch for $safeName (expected ${expectedSha256.substring(0, 8)}…, got ${actualSha.substring(0, 8)}…)',
      );
    }

    return _promotePart(partFile, destination);
  }

  static bool _validContentRange(
    http.StreamedResponse response,
    int offset,
    int? expectedBytes,
  ) {
    String? header;
    for (final entry in response.headers.entries) {
      if (entry.key.toLowerCase() == 'content-range') header = entry.value;
    }
    if (header == null) return false;
    final match = RegExp(
      r'^bytes ([0-9]+)-([0-9]+)/([0-9]+|\*)$',
      caseSensitive: false,
    ).firstMatch(header.trim());
    if (match == null) return false;
    final start = int.tryParse(match.group(1)!);
    final end = int.tryParse(match.group(2)!);
    if (start == null || end == null || start != offset || end < start) {
      return false;
    }
    final totalText = match.group(3)!;
    if (totalText == '*') {
      return expectedBytes == null || expectedBytes <= 0;
    }
    final total = int.tryParse(totalText);
    if (total == null || total <= end) return false;
    if (expectedBytes != null && expectedBytes > 0 && total != expectedBytes) {
      return false;
    }
    return true;
  }

  File _promotePart(File partFile, File destination) =>
      partFile.renameSync(destination.path);

  static Future<String> _sha256File(File file) async {
    final digest = sha256.convert(file.readAsBytesSync());
    return digest.toString().toLowerCase();
  }

  /// Downloads [stateCodes] (verifying SHA-256 and supporting HTTP Range resume)
  /// into [cacheDir] and returns the cached state .bin files.
  ///
  /// Uses per-state entries when present in [manifest]; otherwise falls back to
  /// downloading catalog-pack.zip and extracting only the requested states.
  Future<Map<String, File>> downloadStates(
    List<String> stateCodes, {
    CatalogManifest? manifest,
    CatalogIndex? index,
    void Function(CatalogDownloadProgress progress)? onProgress,
  }) async {
    final codes = stateCodes.map(normalizeStateCode).toSet().toList()..sort();
    if (codes.isEmpty) return const {};

    networkGate.ensureOnline('catalog state download');
    final client = httpClient ?? createHttpClient();
    final owns = httpClient == null;
    try {
      final resolved = manifest ?? await fetchManifest();
      cacheDir.createSync(recursive: true);

      if (resolved.hasAllStates(codes)) {
        final totalBytes = codes.fold<int>(
          0,
          (sum, c) => sum + resolved.states[c]!.size,
        );
        var bytesDoneBefore = 0;
        final out = <String, File>{};

        for (var i = 0; i < codes.length; i++) {
          final code = codes[i];
          final entry = resolved.states[code]!;
          final stateName = index?.stateByCode(code)?.name ?? code;
          final dest = cachedStateFile(code);

          onProgress?.call(
            CatalogDownloadProgress(
              stateCode: code,
              stateName: stateName,
              completedStates: i,
              totalStates: codes.length,
              stateFraction: 0,
              overallFraction: totalBytes > 0
                  ? bytesDoneBefore / totalBytes
                  : i / codes.length,
              receivedBytes: bytesDoneBefore,
              totalBytes: totalBytes,
              message: 'Downloading $stateName (${i + 1} of ${codes.length})…',
            ),
          );

          _writeCachedVersion(code, '');
          await downloadFileResumable(
            client: client,
            url: entry.url,
            expectedSha256: entry.sha256,
            stagingFileName: 'state-$code.bin',
            destination: dest,
            expectedBytes: entry.size > 0 ? entry.size : null,
            onBytes: (received, fileTotal) {
              final stateFrac = fileTotal > 0
                  ? (received / fileTotal).clamp(0.0, 1.0)
                  : 0.0;
              final overallReceived = bytesDoneBefore + received;
              final overallFrac = totalBytes > 0
                  ? (overallReceived / totalBytes).clamp(0.0, 1.0)
                  : ((i + stateFrac) / codes.length).clamp(0.0, 1.0);
              onProgress?.call(
                CatalogDownloadProgress(
                  stateCode: code,
                  stateName: stateName,
                  completedStates: i,
                  totalStates: codes.length,
                  stateFraction: stateFrac,
                  overallFraction: overallFrac,
                  receivedBytes: overallReceived,
                  totalBytes: totalBytes > 0 ? totalBytes : overallReceived,
                  message:
                      'Downloading $stateName (${i + 1} of ${codes.length})…',
                ),
              );
            },
          );
          _writeCachedVersion(code, resolved.version);
          bytesDoneBefore += entry.size > 0 ? entry.size : dest.lengthSync();
          out[code] = dest;
        }
        return out;
      }

      // Graceful fallback when manifest only has legacy catalog-pack.zip.
      if (resolved.packUrl.isEmpty || resolved.packSha256.isEmpty) {
        throw CatalogDownloadException(
          'Manifest has neither per-state packs nor pack_url',
        );
      }
      final zipDest = File(p.join(stagingDir.path, 'catalog-pack.zip'));
      final expectedZipBytes = resolved.packSize;
      await downloadFileResumable(
        client: client,
        url: resolved.packUrl,
        expectedSha256: resolved.packSha256,
        stagingFileName: 'catalog-pack.zip',
        destination: zipDest,
        expectedBytes: expectedZipBytes,
        onBytes: (received, total) {
          final frac = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
          onProgress?.call(
            CatalogDownloadProgress(
              stateCode: codes.first,
              stateName: codes.length == 1
                  ? (index?.stateByCode(codes.first)?.name ?? codes.first)
                  : '${codes.length} states',
              completedStates: 0,
              totalStates: codes.length,
              stateFraction: frac,
              overallFraction: frac * 0.9,
              receivedBytes: received,
              totalBytes: total,
              message: 'Downloading catalog pack…',
            ),
          );
        },
      );

      final wantedFiles = {for (final c in codes) '$c.bin': c};
      final out = <String, File>{};
      Directory? extractDir;
      try {
        stagingDir.createSync(recursive: true);
        extractDir = stagingDir.createTempSync('extract-');
        final archive = ZipDecoder().decodeBytes(
          zipDest.readAsBytesSync(),
          verify: true,
        );
        final staged = <String, File>{};
        for (final file in archive) {
          if (!file.isFile) continue;
          final safe = CatalogUpdateService.safeRelativePath(file.name);
          final base = p.posix.basename(safe);
          final code = wantedFiles[base];
          if (code == null) continue;
          if (file.isSymbolicLink) {
            throw CatalogIntegrityException(
              'Catalog pack contains an invalid $code.bin',
            );
          }
          final content = file.content;
          if (content.length != file.size) {
            throw CatalogIntegrityException(
              'Catalog pack has an incomplete $code.bin',
            );
          }
          final expected = sha256.convert(content).toString().toLowerCase();
          final entrySha = resolved.states[code]?.sha256 ?? '';
          if (entrySha.isNotEmpty && entrySha.toLowerCase() != expected) {
            throw CatalogIntegrityException(
              'SHA-256 mismatch for extracted $code.bin',
            );
          }
          final part = File(p.join(extractDir.path, 'state-$code.bin.part'));
          await part.writeAsBytes(content, flush: true);
          if (part.lengthSync() != file.size ||
              await _sha256File(part) != expected) {
            throw CatalogIntegrityException(
              'Extracted $code.bin failed verification',
            );
          }
          staged[code] = part;
        }
        for (final code in codes) {
          if (!staged.containsKey(code)) {
            throw CatalogDownloadException('Catalog pack missing $code.bin');
          }
        }
        // Promote only after every requested state has been extracted and
        // verified. Each rename replaces one cached file atomically.
        for (final code in codes) {
          final dest = cachedStateFile(code);
          _writeCachedVersion(code, '');
          out[code] = _promotePart(staged[code]!, dest);
          _writeCachedVersion(code, resolved.version);
        }
      } finally {
        try {
          if (extractDir != null && extractDir.existsSync()) {
            extractDir.deleteSync(recursive: true);
          }
          if (zipDest.existsSync()) zipDest.deleteSync();
        } on FileSystemException {
          // Leftover staging files do not affect the installed cache.
        }
      }
      return out;
    } finally {
      if (owns) client.close();
    }
  }

  /// Loads state bytes from [cacheDir] if downloaded.
  Future<Uint8List?> readCachedState(String stateCode) async {
    final file = cachedStateFile(stateCode);
    if (!file.existsSync()) {
      // Migrate caches written by earlier builds under <CODE>.bin.
      final code = normalizeStateCode(stateCode);
      final legacy = File(p.join(cacheDir.path, '$code.bin'));
      if (!legacy.existsSync()) return null;
      legacy.renameSync(file.path);
    }
    return file.readAsBytes();
  }
}
