import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/app_services.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/data/models/pack_info.dart';
import 'package:radio_atlas/data/models/query_filter.dart';

import 'helpers/test_assets.dart';

void main() {
  late Directory root;
  late AppServices services;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('radio_atlas_packs');
    services = await realServices(AppDatabase.openFile('${root.path}/atlas.sqlite'), root);
  });

  tearDown(() {
    services.db.close();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  int inCounty(String fips) => services.db
      .count(FrequencyQuery(countyFips: fips, includeNationwide: false));

  test('packs list 51 states and every county, PA with 67', () {
    final catalog = services.packManager.catalog();
    expect(catalog.where((p) => !p.isCounty).length, 51);
    expect(catalog.where((p) => p.isCounty).length, 3143);
    final pa = catalog.where((p) => p.stateCode == 'PA' && p.isCounty).toList();
    expect(pa.length, 67);
    expect(pa.every((p) => p.recordCount > 0 && p.estimatedBytes > 0), isTrue);
  });

  test('a county can be saved and removed', () async {
    final expected = services.index.byFips['42071']!.recordCount;
    final installed = await services.packManager.installPack('PA-42071', downloadTiles: false);
    expect(installed.status, PackStatus.installed);
    expect(installed.recordCount, expected);
    expect(inCounty('42071'), expected);

    // Saving again must not duplicate channels.
    await services.packManager.installPack('PA-42071', downloadTiles: false);
    expect(inCounty('42071'), expected);

    await services.packManager.deletePack('PA-42071');
    expect(inCounty('42071'), 0);
  });

  test('a whole state fills in only its missing counties', () async {
    await services.packManager.deletePack('DE-10001');
    PackInfo state() => services.packManager.catalog().firstWhere((p) => p.packId == 'state-DE');
    expect(state().status, isNot(PackStatus.installed));
    await services.packManager.installPack('state-DE', downloadTiles: false);
    expect(state().status, PackStatus.installed);
    expect(
      services.db.count(const FrequencyQuery(stateCode: 'DE', includeNationwide: false)),
      state().recordCount,
    );
    await services.packManager.deletePack('state-DE');
    expect(services.db.count(const FrequencyQuery(stateCode: 'DE', includeNationwide: false)), 0);
  });

  test('pausing backs out the unfinished county', () async {
    services.packManager.pause('TX-48201');
    final paused = await services.packManager.installPack('TX-48201', downloadTiles: false);
    expect(paused.status, PackStatus.paused);
    expect(inCounty('48201'), 0);
  });

  test('strict offline skips the map but still saves channels', () async {
    services.networkGate.strictOffline = true;
    final installed = await services.packManager.installPack('NY-36061');
    expect(installed.status, PackStatus.installed);
    expect(installed.tileBytes, 0);
    expect(services.networkGate.allowedRequests, 0);
    expect(inCounty('36061'), greaterThan(0));
  });

  test('storage reports real database size and county count', () {
    final storage = services.packManager.storageBreakdown();
    expect(storage.frequencyCount, services.db.frequencyCount());
    expect(storage.databaseBytes, greaterThan(100000));
    expect(storage.installedPacks, 3); // Delaware
  });
}
