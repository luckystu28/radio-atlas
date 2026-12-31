import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/data/catalog/bundled_catalog.dart';
import 'package:radio_atlas/data/catalog/catalog_update_service.dart';
import 'package:radio_atlas/data/catalog/state_pack_downloader.dart';
import 'package:radio_atlas/data/db/app_database.dart';

const origin = CatalogUpdateService.defaultTrustedOrigin;
const packUrl =
    'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/catalog-pack.zip';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('ra_review');
  });
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  StatePackDownloader downloader({
    http.Client? client,
    Duration idle = const Duration(seconds: 30),
    Duration connect = const Duration(seconds: 30),
  }) => StatePackDownloader(
    rootDir: root,
    networkGate: NetworkGate(),
    httpClient: client,
    timeout: idle,
    connectTimeout: connect,
  );

  String digest(List<int> bytes) => sha256.convert(bytes).toString();

  Map<String, dynamic> manifest(
    List<int> bytes, {
    bool perState = false,
    String file = 'state-DE.bin',
    bool withSize = true,
  }) => {
    'catalog_version': '2026.12.31',
    'pack_url': packUrl,
    'sha256': digest(bytes),
    if (perState)
      'states': {
        'DE': {
          'file': file,
          'url': 'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/state-DE.bin',
          'sha256': digest(bytes),
          if (withSize) 'size': bytes.length,
        },
      },
  };

  group('verified redirects', () {
    for (final target in ['manifest', 'pack']) {
      test(
        'legacy @TARGET_PLACEHOLDER@ rejects a 302 to a disallowed host'
            .replaceAll('@TARGET_PLACEHOLDER@', target),
        () async {
          final db = AppDatabase.memory();
          addTearDown(db.close);
          final bytes = utf8.encode('unused pack');
          final requested = <String>[];
          final client = MockClient((request) async {
            requested.add(request.url.toString());
            expect(request.followRedirects, isFalse);
            final isManifest = request.url.path.endsWith('/manifest.json');
            if ((target == 'manifest' && isManifest) ||
                (target == 'pack' && !isManifest)) {
              return http.Response(
                '',
                302,
                headers: {'location': 'https://evil.example/stolen'},
              );
            }
            return http.Response(jsonEncode(manifest(bytes)), 200);
          });
          final result = await CatalogUpdateService(
            db: db,
            networkGate: NetworkGate(),
            rootDir: root,
            httpClient: client,
          ).checkAndApply(manual: true);
          expect(result.outcome, CatalogUpdateOutcome.failedSilently);
          expect(
            result.message,
            target == 'manifest'
                ? 'Manifest unreachable or invalid'
                : 'Pack download failed',
          );
          expect(requested.length, target == 'manifest' ? 1 : 2);
          expect(requested.any((u) => u.contains('evil.example')), isFalse);
        },
      );
    }

    test(
      'per-state downloader rejects disallowed manifest and pack redirects',
      () async {
        final requested = <Uri>[];
        final client = MockClient((request) async {
          requested.add(request.url);
          expect(request.followRedirects, isFalse);
          return http.Response(
            '',
            302,
            headers: {'location': 'https://evil.example/file'},
          );
        });
        final dl = downloader(client: client);
        await expectLater(
          dl.fetchManifest(),
          throwsA(isA<CatalogDownloadException>()),
        );
        await expectLater(
          dl.downloadStates(
            ['DE'],
            manifest: CatalogManifest.fromJson(
              manifest([1, 2, 3], perState: true),
            ),
          ),
          throwsA(isA<CatalogDownloadException>()),
        );
        expect(requested, hasLength(2));
        expect(requested.every((u) => u.host == 'github.com'), isTrue);
      },
    );

    test('follows allowed redirects and stops after five hops', () async {
      var count = 0;
      var loop = false;
      final client = MockClient((request) async {
        count++;
        expect(request.followRedirects, isFalse);
        if (loop || request.url.host == 'github.com') {
          return http.Response(
            '',
            302,
            headers: {
              'location': loop
                  ? '/luckystu28/radio-atlas/again'
                  : 'https://release-assets.githubusercontent.com/file?sig=abc',
            },
          );
        }
        return http.Response(jsonEncode(manifest([1, 2, 3])), 200);
      });
      final dl = downloader(client: client);
      expect((await dl.fetchManifest()).version, '2026.12.31');
      expect(count, 2);

      loop = true;
      count = 0;
      await expectLater(
        dl.fetchManifest(),
        throwsA(isA<CatalogDownloadException>()),
      );
      expect(count, 6);
    });
  });

  group('URL allowlist', () {
    test('rejects userinfo, nonstandard ports, and dot segments', () {
      final dl = downloader();
      final bad = <String>[
        'https://attacker@objects.githubusercontent.com/file',
        'https://user:pass@github.com/luckystu28/radio-atlas/file',
        'https://@objects.githubusercontent.com/file',
        'https://objects.githubusercontent.com:8443/file',
        'https://objects.githubusercontent.com:80/file',
        'https://objects.githubusercontent.com:/file',
        'https://github.com:8443/luckystu28/radio-atlas/file',
        'https://github.com/luckystu28/radio-atlas/../radio-atlas/file',
        'https://github.com/luckystu28/radio-atlas/%2e%2e/radio-atlas/file',
        'https://github.com/luckystu28/radio-atlas/.%2E/radio-atlas/file',
        'https://github.com/luckystu28/radio-atlas/%252e%252e/radio-atlas/file',
        'https://objects.githubusercontent.com/assets/../file',
        'https://objects.githubusercontent.com/assets/%2e%2E/file',
        'https://objects.githubusercontent.com/assets%2f..%2ffile',
        'https://objects.githubusercontent.com/assets%5c..%5cfile',
        'http://127.0.0.1:8080/file',
        'http://objects.githubusercontent.com/file',
      ];
      for (final url in bad) {
        expect(dl.isTrustedRedirectUrl(url), isFalse, reason: url);
        expect(dl.isTrustedOriginUrl(url), isFalse, reason: url);
      }
      expect(
        dl.isTrustedOriginUrl(
          'https://github.com/luckystu28/radio-atlas/releases/download/catalog-latest/manifest.json',
        ),
        isTrue,
      );
      expect(
        dl.isTrustedRedirectUrl(
          'https://objects.githubusercontent.com:443/file?X-Amz-Signature=abc',
        ),
        isTrue,
      );
      expect(
        dl.isTrustedOriginUrl(
          'https://github.com:443/luckystu28/radio-atlas/file',
        ),
        isTrue,
      );
    });

    for (final location in [
      '../download/file',
      '/luckystu28/radio-atlas/%2e%2e/radio-atlas/file',
      '//@objects.githubusercontent.com/file',
      'https://objects.githubusercontent.com:444/file',
    ]) {
      test(
        'rejects unsafe relative or absolute redirect: @LOC@'.replaceAll(
          '@LOC@',
          location,
        ),
        () async {
          var count = 0;
          final client = MockClient((request) async {
            count++;
            return http.Response('', 302, headers: {'location': location});
          });
          await expectLater(
            downloader(client: client).fetchManifest(),
            throwsA(isA<CatalogDownloadException>()),
          );
          expect(count, 1);
        },
      );
    }
  });

  group('state codes and local paths', () {
    const invalid = [
      '../evil',
      '..',
      '/tmp/evil',
      'D',
      'DEL',
      'D1',
      'DE/..',
      'DE\n',
      '',
    ];

    test('rejects unsafe codes and skips invalid manifest keys', () async {
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        return http.Response('', 404);
      });
      final dl = downloader(client: client);
      final entry = {
        'file': '../../evil',
        'url': packUrl,
        'sha256': digest([1]),
        'size': 1,
      };
      final parsed = CatalogManifest.fromJson({
        ...manifest([1]),
        'states': {
          for (final code in invalid) code: entry,
          'de': entry,
          'PA': entry,
        },
      });
      expect(parsed.states.keys, ['PA']);

      final db = AppDatabase.memory();
      addTearDown(db.close);
      db.setMeta(AppDatabase.loadedStatesMetaKey, 'DE,../evil,PA');
      expect(db.loadedStates(), ['DE', 'PA']);
      db.setLoadedStates(['MD', '../evil']);
      expect(db.loadedStates(), ['MD']);

      for (final code in invalid) {
        expect(
          () => dl.cachedStateFile(code),
          throwsArgumentError,
          reason: code,
        );
        await expectLater(dl.readCachedState(code), throwsArgumentError);
        await expectLater(dl.downloadStates([code]), throwsArgumentError);
        expect(isValidStateCode(code), isFalse);
      }
      expect(requests, 0);
    });

    test('ignores manifest file names and derives state-DE.bin', () async {
      final bytes = [1, 2, 3, 4];
      final dlClient = MockClient.streaming((request, _) async {
        final controller = StreamController<List<int>>();
        // Inspect local files on the next event, while the response is open.
        scheduleMicrotask(() async {
          controller.add(bytes.sublist(0, 2));
          await Future<void>.delayed(const Duration(milliseconds: 30));
          controller.add(bytes.sublist(2));
          await controller.close();
        });
        return http.StreamedResponse(controller.stream, 200);
      });
      final dl = downloader(client: dlClient);
      final observed = <String>{};
      final files = await dl.downloadStates(
        ['DE'],
        manifest: CatalogManifest.fromJson(
          manifest(bytes, perState: true, file: '../../evil.bin'),
        ),
        onProgress: (_) {
          if (dl.stagingDir.existsSync()) {
            observed.addAll(
              dl.stagingDir.listSync().map((f) => p.basename(f.path)),
            );
          }
        },
      );
      expect(observed, {'state-DE.bin.part'});
      expect(
        files['DE']!.path,
        p.join(root.path, 'catalog_cache', 'state-DE.bin'),
      );
      expect(await dl.readCachedState('DE'), bytes);
      expect(File(p.join(root.path, 'evil.bin')).existsSync(), isFalse);

      await expectLater(
        dl.downloadFileResumable(
          client: dlClient,
          url: packUrl,
          expectedSha256: digest(bytes),
          stagingFileName: '../evil.bin',
          destination: files['DE']!,
        ),
        throwsA(isA<CatalogDownloadException>()),
      );
    });

    test('migrates a cache file saved under the previous name', () async {
      final dl = downloader();
      dl.cacheDir.createSync(recursive: true);
      File(p.join(dl.cacheDir.path, 'DE.bin')).writeAsBytesSync([7, 8]);
      expect(await dl.readCachedState('DE'), [7, 8]);
      expect(dl.cachedStateFile('DE').existsSync(), isTrue);
    });
  });

  group('resuming and replacing downloads', () {
    final bytes = [10, 20, 30, 40, 50, 60];

    for (final badRange in <String?>[
      'bytes 0-5/6',
      'bytes 2-5/7',
      'bytes 2-5/*',
      'invalid',
      null,
    ]) {
      test(
        'discards partial data for invalid Content-Range $badRange',
        () async {
          final ranges = <String?>[];
          late StatePackDownloader dl;
          late File part;
          var partialExistedOnRestart = true;
          final client = MockClient((request) async {
            final range = request.headers['range'];
            ranges.add(range);
            if (range != null) {
              return http.Response.bytes(
                [99, 99, 99, 99],
                206,
                headers: {'content-range': ?badRange},
              );
            }
            partialExistedOnRestart = part.existsSync();
            return http.Response.bytes(bytes, 200);
          });
          dl = downloader(client: client);
          dl.stagingDir.createSync(recursive: true);
          dl.cacheDir.createSync(recursive: true);
          part = File(p.join(dl.stagingDir.path, 'state-DE.bin.part'))
            ..writeAsBytesSync(bytes.sublist(0, 2));
          final dest = dl.cachedStateFile('DE')..writeAsBytesSync([1]);
          final files = await dl.downloadStates(
            ['DE'],
            manifest: CatalogManifest.fromJson(manifest(bytes, perState: true)),
          );
          expect(ranges, ['bytes=2-', null]);
          expect(partialExistedOnRestart, isFalse);
          expect(files['DE']!.readAsBytesSync(), bytes);
          expect(dest.readAsBytesSync(), bytes);
          expect(part.existsSync(), isFalse);
        },
      );
    }

    test(
      'resumes a valid range and atomically replaces the cached file',
      () async {
        final client = MockClient((request) async {
          expect(request.headers['range'], 'bytes=2-');
          return http.Response.bytes(
            bytes.sublist(2),
            206,
            headers: {'content-range': 'bytes 2-5/6'},
          );
        });
        final dl = downloader(client: client);
        dl.stagingDir.createSync(recursive: true);
        dl.cacheDir.createSync(recursive: true);
        final part = File(p.join(dl.stagingDir.path, 'state-DE.bin.part'))
          ..writeAsBytesSync(bytes.sublist(0, 2));
        final dest = dl.cachedStateFile('DE')..writeAsBytesSync([1]);
        // A hard link keeps the old inode available so replacement can be observed.
        final oldLink = Link(p.join(root.path, 'old-cache'));
        final linked = await Process.run('ln', [dest.path, oldLink.path]);
        expect(linked.exitCode, 0);
        await dl.downloadStates([
          'DE',
        ], manifest: CatalogManifest.fromJson(manifest(bytes, perState: true)));
        expect(dest.readAsBytesSync(), bytes);
        expect(File(oldLink.path).readAsBytesSync(), [1]);
        expect(part.existsSync(), isFalse);
      },
    );
  });

  group('timeouts', () {
    test(
      'legacy download may exceed the idle timeout while bytes keep arriving',
      () async {
        final chunks = [1, 2, 3, 4, 5, 6];
        final client = MockClient.streaming((request, _) async {
          Stream<List<int>> body() async* {
            for (final c in chunks) {
              await Future<void>.delayed(const Duration(milliseconds: 80));
              yield [c];
            }
          }

          return http.StreamedResponse(body(), 200);
        });
        final dl = downloader(
          client: client,
          idle: const Duration(milliseconds: 300),
        );
        final watch = Stopwatch()..start();
        expect(await dl.fetchVerifiedBytes(client, packUrl), chunks);
        expect(watch.elapsedMilliseconds, greaterThan(300));
      },
    );

    test('stalled state and buffered downloads time out', () async {
      final controllers = <StreamController<List<int>>>[];
      final client = MockClient.streaming((request, _) async {
        final c = StreamController<List<int>>();
        controllers.add(c);
        c.add([1]);
        return http.StreamedResponse(c.stream, 200);
      });
      addTearDown(() {
        for (final c in controllers) {
          unawaited(c.close());
        }
      });
      final dl = downloader(
        client: client,
        idle: const Duration(milliseconds: 100),
      );
      await expectLater(
        dl.fetchVerifiedBytes(client, packUrl),
        throwsA(isA<TimeoutException>()),
      );
      await expectLater(
        dl.downloadStates(
          ['DE'],
          manifest: CatalogManifest.fromJson(manifest([1, 2], perState: true)),
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test(
      'connection timeout stops a request that never returns headers',
      () async {
        final never = Completer<http.StreamedResponse>();
        final client = MockClient.streaming((request, _) => never.future);
        final dl = downloader(
          client: client,
          connect: const Duration(milliseconds: 80),
        );
        await expectLater(dl.fetchManifest(), throwsA(isA<TimeoutException>()));
      },
    );

    test('update service uses generous separate connect and idle timeouts', () {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final service = CatalogUpdateService(
        db: db,
        networkGate: NetworkGate(),
        rootDir: root,
      );
      expect(service.connectTimeout, const Duration(seconds: 30));
      expect(service.timeout, const Duration(seconds: 30));
    });
  });
}
