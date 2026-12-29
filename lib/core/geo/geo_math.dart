import 'dart:math' as math;

class GeoPoint {
  const GeoPoint(this.latitude, this.longitude);
  final double latitude;
  final double longitude;
}

class GeoBounds {
  const GeoBounds({
    required this.minLat,
    required this.maxLat,
    required this.minLon,
    required this.maxLon,
  });

  final double minLat;
  final double maxLat;
  final double minLon;
  final double maxLon;

  bool contains(double lat, double lon) =>
      lat >= minLat && lat <= maxLat && lon >= minLon && lon <= maxLon;
}

class GeoMath {
  static const earthRadiusKm = 6371.0;

  static double toRadians(double deg) => deg * math.pi / 180.0;
  static double toDegrees(double rad) => rad * 180.0 / math.pi;

  static double distanceKm(GeoPoint a, GeoPoint b) {
    final dLat = toRadians(b.latitude - a.latitude);
    final dLon = toRadians(b.longitude - a.longitude);
    final lat1 = toRadians(a.latitude);
    final lat2 = toRadians(b.latitude);
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) * math.cos(lat2) * math.sin(dLon / 2) * math.sin(dLon / 2);
    return 2 * earthRadiusKm * math.asin(math.min(1, math.sqrt(h)));
  }

  static double bearingDegrees(GeoPoint from, GeoPoint to) {
    final lat1 = toRadians(from.latitude);
    final lat2 = toRadians(to.latitude);
    final dLon = toRadians(to.longitude - from.longitude);
    final y = math.sin(dLon) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    return (toDegrees(math.atan2(y, x)) + 360) % 360;
  }

  static GeoPoint destination(GeoPoint start, double distanceKm, double bearingDeg) {
    final angular = distanceKm / earthRadiusKm;
    final bearing = toRadians(bearingDeg);
    final lat1 = toRadians(start.latitude);
    final lon1 = toRadians(start.longitude);
    final lat2 = math.asin(
      math.sin(lat1) * math.cos(angular) +
          math.cos(lat1) * math.sin(angular) * math.cos(bearing),
    );
    final lon2 = lon1 +
        math.atan2(
          math.sin(bearing) * math.sin(angular) * math.cos(lat1),
          math.cos(angular) - math.sin(lat1) * math.sin(lat2),
        );
    return GeoPoint(toDegrees(lat2), (toDegrees(lon2) + 540) % 360 - 180);
  }

  /// Slippy-map tile covering [lat]/[lon] at [zoom].
  static ({int x, int y}) tileFor(double lat, double lon, int zoom) {
    final n = math.pow(2, zoom).toDouble();
    final x = ((lon + 180.0) / 360.0 * n).floor();
    final latRad = toRadians(lat);
    final y = ((1 - math.log(math.tan(latRad) + 1 / math.cos(latRad)) / math.pi) /
            2 *
            n)
        .floor();
    return (x: x.clamp(0, n.toInt() - 1), y: y.clamp(0, n.toInt() - 1));
  }

  static List<({int z, int x, int y})> tilesForBounds(
    GeoBounds bounds, {
    int minZoom = 6,
    int maxZoom = 12,
  }) {
    final tiles = <({int z, int x, int y})>[];
    for (var z = minZoom; z <= maxZoom; z++) {
      final nw = tileFor(bounds.maxLat, bounds.minLon, z);
      final se = tileFor(bounds.minLat, bounds.maxLon, z);
      for (var x = nw.x; x <= se.x; x++) {
        for (var y = nw.y; y <= se.y; y++) {
          tiles.add((z: z, x: x, y: y));
        }
      }
    }
    return tiles;
  }
}
