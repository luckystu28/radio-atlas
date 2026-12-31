import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/app_services.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/pack_info.dart';
import 'package:radio_atlas/data/models/query_filter.dart';
import 'package:radio_atlas/data/packs/pack_install_background.dart';

import 'helpers/test_assets.dart';

void main() {
  late Directory root;
  late AppServices services;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('radio_atlas_bg_packs');
    services = await realServices(
      AppDatabase.openFile('${root.path}/atlas.sqlite'),
      root,
    );
  });

  tearDown(() {
    services.db.close();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  int inCounty(String fips) => services.db.count(
    FrequencyQuery(countyFips: fips, includeNationwide: false),
  );

  test(
    'state and county installs decode and insert on a background isolate',
    () async {
      final isolates = <String>{};
      final fractions = <double>[];
      final index = services.index;
      final run = await PackInstallBackground.start(
        dbPath: services.db.path!,
        bytes: await loadStateFile('PA'),
        stateCode: 'PA',
        counties: index.packOrder('PA'),
        services: index.services,
        sources: index.sources,
        wanted: [
          PackCountyJob(
            packId: 'PA-42071',
            stateCode: 'PA',
            countyFips: '42071',
            name: 'Lancaster County',
          ),
        ],
        version: index.version,
        bytesPerRecord: services.db.bytesPerRecord,
        pauseBeforeStart: false,
        onProgress: (f) {
          fractions.add(f);
          isolates.add(Isolate.current.debugName ?? '');
        },
      );
      expect(await run.done, isFalse);
      expect(inCounty('42071'), index.byFips['42071']!.recordCount);
      expect(fractions, isNotEmpty);
      // Progress callbacks run on the calling isolate.
      expect(isolates, isNot(contains('radio-atlas-pack-install')));
    },
  );

  test(
    'Offline tab state install reports progress and installs every county',
    () async {
      final progress = <double>[];
      final result = await services.packManager.installPack(
        'state-PA',
        downloadTiles: false,
        onProgress: (p) => progress.add(p.progress),
      );
      expect(result.status, PackStatus.installed);
      expect(progress, isNotEmpty);
      expect(progress.last, 1);
      final pa = services.packManager.catalog().firstWhere(
        (p) => p.packId == 'state-PA',
      );
      expect(pa.status, PackStatus.installed);
      expect(
        services.db.count(
          const FrequencyQuery(stateCode: 'PA', includeNationwide: false),
        ),
        pa.recordCount,
      );
    },
  );

  test(
    'pausing a background county install backs out the unfinished county',
    () async {
      services.packManager.pause('PA-42071');
      final paused = await services.packManager.installPack(
        'PA-42071',
        downloadTiles: false,
      );
      expect(paused.status, PackStatus.paused);
      expect(inCounty('42071'), 0);

      final resumed = await services.packManager.resume('PA-42071');
      expect(resumed.status, PackStatus.installed);
      expect(inCounty('42071'), services.index.byFips['42071']!.recordCount);
    },
  );
}
