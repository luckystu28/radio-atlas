import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/core/geo/geo_math.dart';

void main() {
  test('distance between LA and San Diego is about 180 km', () {
    final km = GeoMath.distanceKm(
      const GeoPoint(34.0522, -118.2437),
      const GeoPoint(32.7157, -117.1611),
    );
    expect(km, closeTo(180, 15));
  });

  test('bearing from LA to San Diego is southeast', () {
    final bearing = GeoMath.bearingDegrees(
      const GeoPoint(34.0522, -118.2437),
      const GeoPoint(32.7157, -117.1611),
    );
    expect(bearing, greaterThan(90));
    expect(bearing, lessThan(180));
  });

  test('tile covering of a county bbox is non-empty', () {
    const bounds = GeoBounds(
      minLat: 33.70,
      maxLat: 34.82,
      minLon: -118.95,
      maxLon: -117.65,
    );
    final tiles = GeoMath.tilesForBounds(bounds, minZoom: 8, maxZoom: 9);
    expect(tiles, isNotEmpty);
  });
}
