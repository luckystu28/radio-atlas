import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:radio_atlas/core/geo/geo_math.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/data/packs/map_style.dart';
import 'package:radio_atlas/data/packs/tile_cache.dart';

final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, ...List.filled(200, 1)]);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('radio_atlas_tiles'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('styles use working hosts, never OpenStreetMap or CARTO', () {
    expect(MapStyle.values.map((s) => s.label), ['Topo', 'Street', 'Dark', 'Satellite']);
    for (final style in MapStyle.values) {
      final uri = style.tileUri(8, 73, 96);
      expect(uri.scheme, 'https');
      expect(uri.path, endsWith('/tile/8/96/73'), reason: 'ArcGIS order is z/y/x');
      expect(['basemap.nationalmap.gov', 'server.arcgisonline.com'], contains(uri.host));
    }
    expect(MapStyle.values.where((s) => s.downloadable), [MapStyle.topo]);
  });

  test('tiles are fetched once with our user agent, then served offline', () async {
    final requests = <http.BaseRequest>[];
    final gate = NetworkGate();
    final cache = TileCache(
      rootDir: dir,
      networkGate: gate,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response.bytes(_jpeg, 200);
      }),
    );
    final both = await Future.wait([cache.getTile(8, 73, 96), cache.getTile(8, 73, 96)]);
    expect(both, everyElement(_jpeg));
    expect(requests.length, 1);
    expect(requests.single.headers['User-Agent'], TileCache.userAgent);
    expect(TileCache.userAgent, contains('com.radioatlas.radio_atlas'));

    gate.strictOffline = true;
    expect(await cache.getTile(8, 73, 96), _jpeg);
    // A style that was never viewed falls back to the saved map.
    expect(await cache.getTile(8, 73, 96, style: MapStyle.dark), _jpeg);
    expect(await cache.getTile(8, 1, 1), isNull);
    expect(requests.length, 1);
  });

  test('errors and non-images are reported and never cached', () async {
    var status = 403;
    final cache = TileCache(
      rootDir: dir,
      networkGate: NetworkGate(),
      client: MockClient((_) async => http.Response('blocked ' * 20, status)),
    );
    expect(await cache.getTile(5, 1, 1), isNull);
    expect(cache.problem.value, contains('HTTP 403'));
    status = 200; // an HTML page with a 200
    expect(await cache.getTile(5, 1, 1), isNull);
    expect(cache.hasTile(5, 1, 1), isFalse);
  });

  test('old OpenStreetMap cache is removed', () async {
    File('${dir.path}/8/73/96.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_jpeg);
    final cache = TileCache(rootDir: dir, networkGate: NetworkGate());
    await cache.ensureReady();
    expect(Directory('${dir.path}/8').existsSync(), isFalse);
  });

  test('region download saves every tile and reports its size', () async {
    final cache = TileCache(
      rootDir: dir,
      networkGate: NetworkGate(),
      client: MockClient((_) async => http.Response.bytes(_jpeg, 200)),
    );
    const lancaster = GeoBounds(minLat: 39.72, maxLat: 40.32, minLon: -76.72, maxLon: -75.87);
    final zoom = TileCache.zoomForBudget(lancaster, minZoom: 7, maxZoom: 13);
    final result = await cache.downloadRegion(
      bounds: lancaster,
      jobId: 't',
      minZoom: 7,
      maxZoom: zoom,
    );
    expect(result.done, isTrue);
    expect(result.missing, 0);
    expect(result.total, inInclusiveRange(20, 400));
    expect(result.bytes, result.total * _jpeg.length);
    expect(cache.cacheBytes(), result.bytes);
  });
}
