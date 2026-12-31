import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/core/csv.dart';
import 'package:radio_atlas/core/network/connectivity_probe.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/db/favorites_backup.dart';
import 'package:radio_atlas/data/importers/json_importer.dart';
import 'package:radio_atlas/data/importers/sqlite_importer.dart';
import 'package:radio_atlas/data/importers/text_encoding.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';
import 'package:radio_atlas/data/presets/preset_generator.dart';
import 'package:radio_atlas/data/presets/preset_models.dart';
import 'package:sqlite3/sqlite3.dart';

FrequencyRecord channel(
  String name, {
  String service = 'Amateur/Ham',
  double? offset = -600000,
}) => FrequencyRecord(
  frequencyHz: 146745000,
  offsetHz: offset,
  mode: 'FM',
  serviceType: service,
  stateCode: 'PA',
  countyName: 'Lancaster',
  countyFips: '42071',
  callsign: name,
  latitude: 39.880489,
  longitude: -76.268426,
);

List<Map<String, String>> table(String csv) {
  final rows = CsvCodecUtil.decode(csv);
  return [
    for (final row in rows.skip(1))
      {for (var i = 0; i < rows.first.length; i++) rows.first[i]: row[i]},
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final prefixes = [
    '=SUM(1:1)',
    '+cmd',
    '-cmd',
    '@cmd',
    '${String.fromCharCode(9)}tab',
    '${String.fromCharCode(13)}cr',
  ];
  final exporters = <PresetFormat, List<String>>{
    PresetFormat.chirpCsv: ['Name', 'Comment', 'Frequency', 'Offset'],
    PresetFormat.unidenSentinelCsv: [
      'Name',
      'Service Type',
      'Frequency',
      'Longitude',
    ],
    PresetFormat.whistlerEzScanCsv: [
      'Alpha Tag',
      'Service Type',
      'Frequency',
      'Delay',
    ],
    PresetFormat.dmrCodeplugCsv: [
      'Channel Name',
      'Comment',
      'Rx Frequency',
      'Tx Frequency',
    ],
    PresetFormat.sdrPlusPlusCsv: ['name', 'name', 'frequency', 'bandwidth'],
  };

  for (final entry in exporters.entries) {
    test(
      '${entry.key.name} neutralizes formula text and preserves numbers',
      () {
        final generated = PresetGenerator().generate(
          records: [
            for (var i = 0; i < prefixes.length; i++)
              FrequencyRecord(
                frequencyHz: 146700000 + i * 15000,
                offsetHz: i.isEven ? -600000 : 600000,
                mode: 'FM',
                serviceType: prefixes[i],
                stateCode: 'PA',
                countyName: 'Lancaster',
                countyFips: '42071',
                callsign: prefixes[i],
                latitude: 39.880489,
                longitude: -76.268426,
              ),
            const FrequencyRecord(
              frequencyHz: 146800000,
              mode: 'FM',
              serviceType: 'Amateur/Ham',
              stateCode: 'PA',
              countyName: 'Lancaster',
              countyFips: '42071',
              callsign: 'Normal',
            ),
          ],
          options: PresetOptions(
            format: entry.key,
            nameLength: 32,
            bandFilter: PresetBandFilter.all,
          ),
        );
        final rows = table(generated.contents);
        expect(rows, hasLength(prefixes.length + 1));
        for (var i = 0; i < prefixes.length; i++) {
          // Exported names trim leading whitespace; other text keeps it.
          final name = prefixes[i];
          expect(
            rows[i][entry.value[0]],
            name.trimLeft() != name || name.startsWith("'")
                ? name.trim()
                : "'$name",
          );
          if (entry.value[1] != entry.value[0]) {
            expect(
              rows[i][entry.value[1]],
              startsWith("'${prefixes[i].replaceAll(String.fromCharCode(13), String.fromCharCode(10))}"),
            );
          }
          expect(rows[i][entry.value[2]], isNot(startsWith("'")));
          expect(rows[i][entry.value[3]], isNot(startsWith("'")));
          if (entry.key == PresetFormat.chirpCsv) {
            expect(rows[i]['Duplex'], i.isEven ? '-' : '+');
          }
          if (entry.key == PresetFormat.unidenSentinelCsv) {
            expect(rows[i]['Longitude'], '-76.26843');
          }
        }
        expect(rows.last[entry.value[0]], 'Normal');
      },
    );
  }

  test(
    'JSON importer skips nothing silently and rejects non-object records',
    () {
      final ok = JsonImporter().parse(
        jsonEncode([
          {'frequency_hz': 146745000, 'callsign': 'KX3B'},
        ]),
      );
      expect(ok.single.frequencyHz, 146745000);
      for (final bad in <Object?>[
        null,
        3,
        'text',
        [1],
      ]) {
        expect(
          () => JsonImporter().parse(jsonEncode([bad])),
          throwsA(isA<FormatException>()),
        );
      }
    },
  );

  test('SQLite importer reads frequencies stored as text', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    db.execute(
      'CREATE TABLE frequencies (frequency_hz, frequency_mhz, frequency, callsign)',
    );
    db.execute(
      "INSERT INTO frequencies VALUES "
      "('146745000', NULL, NULL, 'A'),"
      "(NULL, '450.5', NULL, 'B'),"
      "(NULL, NULL, '462.5625', 'C'),"
      "(NULL, NULL, '850000000', 'D'),"
      "(NULL, 'bad', x'00', 'E'),"
      "(NULL, NULL, NULL, 'F')",
    );
    final rows = SqliteImporter().parseDatabase(db);
    expect(
      {for (final r in rows) r.callsign: r.frequencyHz},
      {'A': 146745000.0, 'B': 450500000.0, 'C': 462562500.0, 'D': 850000000.0},
    );
  });

  test('imported text decodes UTF-8 or falls back to Windows-1252', () {
    expect(decodeImportedText(utf8.encode('Café · 東京')), 'Café · 東京');
    expect(
      decodeImportedText([
        0x43,
        0x61,
        0x66,
        0xE9,
        0x20,
        0x80,
        0x20,
        0x93,
        0x94,
      ]),
      'Café € “”',
    );
  });

  group('Strict Offline HTTP client', () {
    late HttpServer server;
    late NetworkGate gate;
    late HttpClient client;
    late List<String> received;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      received = [];
      server.listen((request) {
        received.add(
          '${request.method}:${request.headers.value('user-agent') ?? ''}',
        );
        request.response.close();
      });
      gate = NetworkGate();
      StrictOfflineHttpOverrides.gate = gate;
      client = StrictOfflineHttpOverrides().createHttpClient(null);
    });

    tearDown(() async {
      client.close(force: true);
      await server.close(force: true);
      StrictOfflineHttpOverrides.gate = null;
    });

    test('forwards and blocks every request method', () async {
      final host = server.address.address;
      final port = server.port;
      final uri = Uri.parse('http://127.0.0.1:$port/');
      client.userAgent = 'RadioAtlas-test';
      final requests = <Future<HttpClientRequest> Function()>[
        () => client.open('GET', host, port, '/'),
        () => client.openUrl('GET', uri),
        () => client.get(host, port, '/'),
        () => client.getUrl(uri),
        () => client.post(host, port, '/'),
        () => client.postUrl(uri),
        () => client.put(host, port, '/'),
        () => client.putUrl(uri),
        () => client.delete(host, port, '/'),
        () => client.deleteUrl(uri),
        () => client.patch(host, port, '/'),
        () => client.patchUrl(uri),
        () => client.head(host, port, '/'),
        () => client.headUrl(uri),
      ];
      for (final request in requests) {
        final response = await (await request()).close();
        await response.drain<void>();
      }
      expect(received.map((r) => r.split(':').first), [
        'GET',
        'GET',
        'GET',
        'GET',
        'POST',
        'POST',
        'PUT',
        'PUT',
        'DELETE',
        'DELETE',
        'PATCH',
        'PATCH',
        'HEAD',
        'HEAD',
      ]);
      expect(received.every((r) => r.endsWith(':RadioAtlas-test')), isTrue);

      gate.strictOffline = true;
      for (final request in requests) {
        expect(request, throwsA(isA<OfflineBlockedException>()));
      }
      expect(received, hasLength(14));
      expect(gate.blockedAttempts, requests.length);
    });

    test('forwards configuration and closes while offline', () {
      client.idleTimeout = const Duration(seconds: 3);
      client.connectionTimeout = const Duration(seconds: 4);
      client.maxConnectionsPerHost = 2;
      client.autoUncompress = false;
      client.userAgent = 'test';
      expect(client.idleTimeout, const Duration(seconds: 3));
      expect(client.connectionTimeout, const Duration(seconds: 4));
      expect(client.maxConnectionsPerHost, 2);
      expect(client.autoUncompress, isFalse);
      expect(client.userAgent, 'test');

      client.authenticate = null;
      client.connectionFactory = null;
      client.findProxy = null;
      client.authenticateProxy = null;
      client.badCertificateCallback = null;
      client.keyLog = null;
      client.addCredentials(
        Uri.parse('https://example.com/'),
        'realm',
        HttpClientBasicCredentials('user', 'password'),
      );
      client.addProxyCredentials(
        'example.com',
        443,
        'realm',
        HttpClientBasicCredentials('user', 'password'),
      );
      gate.strictOffline = true;
      client.close(force: true);
      expect(
        () => client.getUrl(Uri.parse('http://127.0.0.1/')),
        throwsA(isA<OfflineBlockedException>()),
      );
    });
  });

  test(
    'connectivity errors and missing values are treated as metered',
    () async {
      const channel = MethodChannel('test/connectivity');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const probe = PlatformConnectivityProbe(channel: channel);

      Future<NetworkStatus> reply(Object? value) {
        messenger.setMockMethodCallHandler(channel, (call) async => value);
        return probe.check();
      }

      expect(
        (await reply({'type': 'wifi', 'metered': false})).isMetered,
        isFalse,
      );
      expect((await reply(null)).isMetered, isTrue);
      expect((await reply({'type': 'wifi'})).isMetered, isTrue);
      expect((await reply({'type': 4, 'metered': false})).isMetered, isTrue);
      expect(
        (await reply({'type': 'wifi', 'metered': 'no'})).isMetered,
        isTrue,
      );

      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'failed');
      });
      expect((await probe.check()).isMetered, isTrue);

      messenger.setMockMethodCallHandler(channel, (call) async {
        throw MissingPluginException();
      });
      expect((await probe.check()).isMetered, !kIsWeb && Platform.isAndroid);
    },
  );

  test('favorites snapshot restores into a new database', () {
    final root = Directory.systemTemp.createTempSync('ra_favorites');
    final source = AppDatabase.memory();
    final restored = AppDatabase.memory();
    addTearDown(() {
      source.close();
      restored.close();
      root.deleteSync(recursive: true);
    });
    final file = File('${root.path}/${FavoritesBackup.fileName}');
    source.insertFrequencies([
      channel('KX3B').copyWith(isFavorite: true),
      channel('Other'),
    ]);
    expect(FavoritesBackup.initialize(source, file, freshDb: true), isTrue);
    expect(FavoritesBackup.initialize(restored, file, freshDb: true), isTrue);
    final rows = restored.raw.select(
      'SELECT callsign, is_favorite FROM frequencies',
    );
    expect(rows, hasLength(1));
    expect(rows.single['callsign'], 'KX3B');
    expect(rows.single['is_favorite'], 1);
    expect(restored.loadedStates(), isEmpty);

    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('@xml/backup_rules'));
    expect(manifest, contains('@xml/data_extraction_rules'));
  });

  test('SQLite memory mapping is smaller on 32-bit', () {
    expect(AppDatabase.mmapSizeForPointerSize(4), 32 * 1024 * 1024);
    expect(AppDatabase.mmapSizeForPointerSize(8), 256 * 1024 * 1024);
  });
}
