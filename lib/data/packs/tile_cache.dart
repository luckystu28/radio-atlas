import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../core/geo/geo_math.dart';
import '../../core/network/app_user_agent.dart';
import '../../core/network/network_gate.dart';
import 'map_style.dart';

class TileCache {
  TileCache({
    required this.rootDir,
    required this.networkGate,
    http.Client? client,
  }) : _client = client ?? http.Client();

  static Future<String> get userAgent => AppUserAgent.get();

  final Directory rootDir;
  final NetworkGate networkGate;
  final http.Client _client;
  final Map<String, Future<Uint8List?>> _pending = {};

  /// Last tile failure in plain words, or null once tiles load again.
  final ValueNotifier<String?> problem = ValueNotifier(null);

  File tileFile(int z, int x, int y, {MapStyle style = MapStyle.topo, bool labels = false}) =>
      File(p.join(rootDir.path, labels ? '${style.name}_labels' : style.name, '$z', '$x', '$y'));

  Future<void> ensureReady() async {
    if (!rootDir.existsSync()) rootDir.createSync(recursive: true);
    // Version 1.0 kept OpenStreetMap tiles, including "access blocked"
    // pictures, straight under tiles/<zoom>. Those must not be shown again.
    for (final entity in rootDir.listSync()) {
      if (entity is Directory &&
          (int.tryParse(p.basename(entity.path)) != null ||
              const {
                'street',
                'dark',
                'dark_labels',
                'satellite',
              }.contains(p.basename(entity.path)))) {
        // Remove cached tiles from retired map layers.
        entity.deleteSync(recursive: true);
      }
    }
  }

  bool hasTile(int z, int x, int y, {MapStyle style = MapStyle.topo, bool labels = false}) =>
      tileFile(z, x, y, style: style, labels: labels).existsSync();

  Future<Uint8List?> readTile(
    int z,
    int x,
    int y, {
    MapStyle style = MapStyle.topo,
    bool labels = false,
  }) async {
    final file = tileFile(z, x, y, style: style, labels: labels);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    return isImage(bytes) ? bytes : null;
  }

  /// Device first, then network. Returns null when neither has the tile.
  Future<Uint8List?> getTile(
    int z,
    int x,
    int y, {
    MapStyle style = MapStyle.topo,
    bool labels = false,
  }) async {
    final cached = await readTile(z, x, y, style: style, labels: labels);
    if (cached != null) return cached;
    Uint8List? bytes;
    if (!networkGate.strictOffline) {
      final key = '${style.name}/$labels/$z/$x/$y';
      bytes = await (_pending[key] ??= _download(z, x, y, style, labels).whenComplete(() {
        _pending.remove(key);
      }));
    }
    if (bytes == null && !labels && style != MapStyle.topo && z <= MapStyle.topo.maxNativeZoom) {
      // Downloaded packs hold the USGS map, so use it when a style is missing.
      return getTile(z, x, y);
    }
    return bytes;
  }

  Future<Uint8List?> _download(int z, int x, int y, MapStyle style, bool labels) async {
    networkGate.ensureOnline('Map tile download blocked by Strict Offline Mode.');
    final uri = style.tileUri(z, x, y);
    final agent = await AppUserAgent.get();
    String failure = '';
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _client
            .get(uri, headers: {'User-Agent': agent, 'Accept': 'image/*'})
            .timeout(const Duration(seconds: 15));
        if (response.statusCode == 200 && isImage(response.bodyBytes)) {
          final file = tileFile(z, x, y, style: style, labels: labels);
          await file.parent.create(recursive: true);
          final temp = File('${file.path}.part');
          await temp.writeAsBytes(response.bodyBytes);
          await temp.rename(file.path);
          problem.value = null;
          return response.bodyBytes;
        }
        failure = 'HTTP ${response.statusCode} from ${uri.host}';
        // USGS has no tiles far outside the US; that isn't a fault.
        if (response.statusCode == 404) return null;
        if (response.statusCode < 500) break;
      } on OfflineBlockedException {
        return null;
      } on TimeoutException {
        failure = '${uri.host} timed out';
      } catch (_) {
        failure = 'no connection to ${uri.host}';
      }
    }
    problem.value = 'Map tiles unavailable: $failure';
    return null;
  }

  static bool isImage(Uint8List b) {
    if (b.length < 60) return false;
    final png = b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;
    final jpeg = b[0] == 0xFF && b[1] == 0xD8;
    return png || jpeg;
  }

  int cacheBytes() {
    if (!rootDir.existsSync()) return 0;
    var total = 0;
    for (final entity in rootDir.listSync(recursive: true)) {
      if (entity is File) total += entity.lengthSync();
    }
    return total;
  }

  Future<void> clear() async {
    if (rootDir.existsSync()) await rootDir.delete(recursive: true);
    rootDir.createSync(recursive: true);
  }

  /// Deepest zoom that keeps a region within [maxTiles].
  static int zoomForBudget(GeoBounds bounds, {int minZoom = 6, int maxZoom = 12, int maxTiles = 400}) {
    var total = 0;
    for (var z = minZoom; z <= maxZoom; z++) {
      final nw = GeoMath.tileFor(bounds.maxLat, bounds.minLon, z);
      final se = GeoMath.tileFor(bounds.minLat, bounds.maxLon, z);
      total += (se.x - nw.x + 1) * (se.y - nw.y + 1);
      if (total > maxTiles) return z - 1 < minZoom ? minZoom : z - 1;
    }
    return maxZoom;
  }

  Future<TileDownloadProgress> downloadRegion({
    required GeoBounds bounds,
    required String jobId,
    int minZoom = 6,
    int maxZoom = 11,
    bool Function()? isPaused,
    void Function(TileDownloadProgress progress)? onProgress,
  }) async {
    final tiles = GeoMath.tilesForBounds(bounds, minZoom: minZoom, maxZoom: maxZoom);
    var completed = 0;
    var missing = 0;
    var bytes = 0;
    TileDownloadProgress report({bool paused = false, bool done = false}) => TileDownloadProgress(
      jobId: jobId,
      completed: completed,
      total: tiles.length,
      missing: missing,
      bytes: bytes,
      paused: paused,
      done: done,
    );
    const lanes = 4;
    for (var i = 0; i < tiles.length; i += lanes) {
      if (isPaused?.call() == true) return report(paused: true);
      final batch = tiles.skip(i).take(lanes);
      final results = await Future.wait(batch.map((t) => getTile(t.z, t.x, t.y)));
      for (final tile in results) {
        tile == null ? missing++ : bytes += tile.length;
      }
      completed += results.length;
      onProgress?.call(report());
      // Stop early instead of hammering a server that isn't answering.
      if (missing >= 12 && missing == completed) break;
    }
    return report(done: true);
  }
}

class TileDownloadProgress {
  const TileDownloadProgress({
    required this.jobId,
    required this.completed,
    required this.total,
    this.missing = 0,
    this.bytes = 0,
    this.paused = false,
    this.done = false,
  });

  final String jobId;
  final int completed;
  final int total;
  final int missing;
  final int bytes;
  final bool paused;
  final bool done;

  double get fraction => total == 0 ? 1 : completed / total;
}
