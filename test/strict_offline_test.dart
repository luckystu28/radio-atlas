import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/data/packs/tile_cache.dart';

void main() {
  test('strict offline gate throws and counts blocked attempts', () {
    final gate = NetworkGate(strictOffline: true);
    expect(() => gate.ensureOnline(), throwsA(isA<OfflineBlockedException>()));
    expect(gate.blockedAttempts, 1);
    expect(gate.allowedRequests, 0);
  });

  test('online gate allows requests', () {
    final gate = NetworkGate();
    gate.ensureOnline();
    expect(gate.allowedRequests, 1);
  });

  test('tile cache refuses network fetches in strict offline mode', () async {
    final dir = Directory.systemTemp.createTempSync('radio_atlas_tiles');
    addTearDown(() => dir.deleteSync(recursive: true));
    final gate = NetworkGate(strictOffline: true);
    final cache = TileCache(rootDir: dir, networkGate: gate);
    final bytes = await cache.getTile(4, 1, 1);
    expect(bytes, isNull);
    expect(gate.allowedRequests, 0);
  });

  test('HttpOverrides block dart:io clients when strict offline', () async {
    final gate = NetworkGate(strictOffline: true);
    StrictOfflineHttpOverrides.gate = gate;
    final previous = HttpOverrides.current;
    HttpOverrides.global = StrictOfflineHttpOverrides();
    addTearDown(() {
      HttpOverrides.global = previous;
    });
    final client = HttpClient();
    expect(
      () => client.getUrl(Uri.parse('https://example.com')),
      throwsA(isA<OfflineBlockedException>()),
    );
    client.close(force: true);
  });
}
