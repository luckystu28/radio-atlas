import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/app_services.dart';
import 'package:radio_atlas/core/network/connectivity_probe.dart';
import 'package:radio_atlas/core/network/network_gate.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/features/legal/terms.dart';
import 'package:radio_atlas/features/settings/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/foundation.dart';
import 'package:radio_atlas/core/font_licenses.dart';
import 'package:radio_atlas/data/catalog/bundled_catalog.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';
import 'package:radio_atlas/widgets/ui_kit.dart';

import 'helpers/test_assets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final pubVersion = File('pubspec.yaml')
      .readAsLinesSync()
      .firstWhere((line) => line.startsWith('version:'))
      .split(':')
      .last
      .trim();

  void mockPackage(String version, String build) {
    PackageInfo.setMockInitialValues(
      appName: 'Radio Atlas',
      packageName: 'com.radioatlas.radio_atlas',
      version: version,
      buildNumber: build,
      buildSignature: '',
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({
      Terms.acceptedVersionKey: Terms.currentVersion,
      AppController.autoUpdateModeKey: 'off',
    });
    mockPackage(pubVersion.split('+').first, pubVersion.split('+').last);
  });

  tearDown(() {
    Terms.debugBypassInTests = true;
    mockPackage(pubVersion.split('+').first, pubVersion.split('+').last);
  });

  Future<AppController> makeController(
    WidgetTester tester, {
    List<String> states = const ['DE'],
  }) async {
    final root = Directory.systemTemp.createTempSync('ra_followup');
    final db = AppDatabase.memory();
    AppController? controller;
    addTearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      controller?.dispose();
      db.close();
      root.deleteSync(recursive: true);
    });
    await tester.runAsync(() async {
      final index = loadIndex();
      AppServices services;
      if (states.isEmpty) {
        await CatalogSeeder.seedSelectedStates(
          db,
          index,
          const [],
          loadStateFile,
        );
        services = await AppServices.fromParts(
          db: db,
          root: root,
          index: index,
          loadState: loadStateFile,
          networkGate: NetworkGate(strictOffline: false),
          connectivityProbe: FakeConnectivityProbe(NetworkStatus.wifiUnmetered),
          usePlaceholderTiles: true,
        );
      } else {
        await CatalogSeeder.seedSelectedStates(
          db,
          index,
          states,
          loadStateFile,
          versionOverride: '2027.01.03',
        );
        services = await AppServices.fromParts(
          db: db,
          root: root,
          index: index,
          loadState: loadStateFile,
          usePlaceholderTiles: true,
        );
      }
      controller = AppController(services);
      await controller!.init();
    });
    return controller!;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> showSettings(WidgetTester tester, AppController c) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 10000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: c,
        child: MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.build(c.activePalette),
          home: const SettingsPage(),
        ),
      ),
    );
    await settle(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-app-version')),
      500,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await settle(tester);
  }

  testWidgets('About opens licenses with app details and opens source code', (
    tester,
  ) async {
    final c = await makeController(tester);
    final opened = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Terms.externalLinks,
      (call) async {
        opened.add((call.arguments as Map)['url']);
        return true;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        Terms.externalLinks,
        null,
      ),
    );
    await showSettings(tester, c);
    expect(
      find.byKey(const ValueKey('settings-gpl-notice')),
      findsOneWidget,
    );
    expect(find.text(gplNotice), findsOneWidget);
    final source = find.byKey(const ValueKey('settings-source-code'));
    await tester.ensureVisible(source);
    await tester.tap(source);
    await settle(tester);
    expect(opened, ['https://github.com/luckystu28/radio-atlas']);

    final licenses = find.byKey(const ValueKey('settings-licenses'));
    await tester.ensureVisible(licenses);
    await tester.tap(licenses);
    await settle(tester);
    expect(find.byType(LicensePage), findsOneWidget);
    final page = tester.widget<LicensePage>(find.byType(LicensePage));
    expect(page.applicationName, 'Radio Atlas');
    expect(page.applicationVersion, pubVersion.split('+').first);
    expect(page.applicationIcon, isNotNull);
    expect(find.text('Radio Atlas'), findsWidgets);
    expect(find.byType(AppLogo), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('font licenses are registered with the full OFL text', () async {
    registerFontLicenses();
    final entries = await LicenseRegistry.licenses.toList();
    const copyrights = {
      'Inter': 'Copyright 2016 The Inter Project Authors (https://github.com/rsms/inter)',
      'JetBrains Mono': 'Copyright 2020 The JetBrains Mono Project Authors (https://github.com/JetBrains/JetBrainsMono)',
    };
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final entry in copyrights.entries) {
      final matches = entries
          .where((e) => e.packages.contains(entry.key))
          .toList();
      expect(matches, hasLength(1));
      final text = matches.single.paragraphs.map((p) => p.text).join(' ');
      expect(text, contains(entry.value));
      expect(text, contains('SIL OPEN FONT LICENSE Version 1.1'));
      expect(text, contains('PERMISSION & CONDITIONS'));
      expect(text, contains('DISCLAIMER'));
      expect(pubspec, contains('    - ${fontLicenseAssets[entry.key]!}'));
    }
  });

  testWidgets('data sources show and open every source URL', (tester) async {
    final c = await makeController(tester);
    final opened = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Terms.externalLinks,
      (call) async {
        opened.add((call.arguments as Map)['url']);
        return true;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        Terms.externalLinks,
        null,
      ),
    );
    await showSettings(tester, c);
    const sources = {
      'FCC licence database (ULS)': ['https://www.fcc.gov/uls'],
      'FCC FM and AM queries': [
        'https://transition.fcc.gov/fcc-bin/fmq',
        'https://transition.fcc.gov/fcc-bin/amq',
      ],
      'NOAA/NWS': ['https://www.weather.gov/nwr/'],
      'OurAirports': ['https://ourairports.com/data/'],
      'HearHam.com': ['https://hearham.com/repeaters'],
      'FCC Part 95': [
        'https://www.ecfr.gov/current/title-47/chapter-I/subchapter-D/part-95',
      ],
      'CISA': ['https://www.cisa.gov/'],
      'US Coast Guard': [
        'https://www.navcen.uscg.gov/us-vhf-channel-information',
      ],
      'US Census Bureau': ['https://www.census.gov/'],
      'USGS': ['https://www.usgs.gov/'],
    };
    final expected = <String>[];
    for (final entry in sources.entries) {
      expect(find.text(entry.key), findsOneWidget);
      for (final url in entry.value) {
        final link = find.text(url);
        expect(link, findsOneWidget);
        await tester.ensureVisible(link);
        await tester.tap(link);
        await tester.pump();
        expected.add(url);
      }
    }
    expect(opened, expected);
    expect(
      find.textContaining('MarineWaypoints', findRichText: true),
      findsNothing,
    );
    expect(
      find.textContaining(
        'Radio Atlas is an independent app and is not affiliated with, endorsed by, or representing any government agency or data provider.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        RegExp('donat|voluntary support', caseSensitive: false),
      ),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
  });

  test('bundled marine channels match USCG NAVCEN', () async {
    final index = loadIndex();
    final records = <String, FrequencyRecord>{};
    StatePackReader(
      File('assets/catalog/US.bin').readAsBytesSync(),
      stateCode: 'US',
      counties: index.packOrder('US'),
      services: index.services,
      sources: index.sources,
    ).read((r) {
      if (r.serviceType == 'Marine') records[r.callsign!] = r;
    });
    // Channel: ship transmit MHz / ship receive MHz, NAVCEN U.S. VHF table.
    const expected = <String, List<double?>>{
      'Marine 1001': [156.050, 156.050],
      'Marine 1005': [156.250, 156.250],
      'Marine 06': [156.300, 156.300],
      'Marine 1007': [156.350, 156.350],
      'Marine 08': [156.400, 156.400],
      'Marine 09': [156.450, 156.450],
      'Marine 10': [156.500, 156.500],
      'Marine 11': [156.550, 156.550],
      'Marine 12': [156.600, 156.600],
      'Marine 13': [156.650, 156.650],
      'Marine 14': [156.700, 156.700],
      'Marine 15': [null, 156.750],
      'Marine 16': [156.800, 156.800],
      'Marine 17': [156.850, 156.850],
      'Marine 1018': [156.900, 156.900],
      'Marine 1019': [156.950, 156.950],
      'Marine 20': [157.000, 161.600],
      'Marine 1020': [157.000, 157.000],
      'Marine 1021': [157.050, 157.050],
      'Marine 1022': [157.100, 157.100],
      'Marine 1023': [157.150, 157.150],
      'Marine 24': [157.200, 161.800],
      'Marine 25': [157.250, 161.850],
      'Marine 26': [157.300, 161.900],
      'Marine 27': [157.350, 161.950],
      'Marine 28': [157.400, 162.000],
      'Marine 1063': [156.175, 156.175],
      'Marine 1065': [156.275, 156.275],
      'Marine 1066': [156.325, 156.325],
      'Marine 67': [156.375, 156.375],
      'Marine 68': [156.425, 156.425],
      'Marine 69': [156.475, 156.475],
      'Marine 70': [156.525, 156.525],
      'Marine 71': [156.575, 156.575],
      'Marine 72': [156.625, 156.625],
      'Marine 73': [156.675, 156.675],
      'Marine 74': [156.725, 156.725],
      'Marine 77': [156.875, 156.875],
      'Marine 1078': [156.925, 156.925],
      'Marine 1079': [156.975, 156.975],
      'Marine 1080': [157.025, 157.025],
      'Marine 1081': [157.075, 157.075],
      'Marine 1082': [157.125, 157.125],
      'Marine 1083': [157.175, 157.175],
      'Marine 84': [157.225, 161.825],
      'Marine 85': [157.275, 161.875],
      'Marine 86': [157.325, 161.925],
      'Marine 87': [157.375, 157.375],
      'Marine 88': [157.425, 157.425],
      'AIS 1': [161.975, 161.975],
      'AIS 2': [162.025, 162.025],
    };
    expect(records.keys.toSet(), expected.keys.toSet());
    for (final entry in expected.entries) {
      final r = records[entry.key]!;
      final tx = entry.value[0];
      final rx = entry.value[1]!;
      expect(r.frequencyHz, rx * 1000000, reason: entry.key);
      expect(
        r.inputFrequencyHz ?? r.frequencyHz,
        (tx ?? rx) * 1000000,
        reason: entry.key,
      );
    }
    expect(
      records['Marine 1005']!.licensee,
      'Port Operations or VTS in the Houston, New Orleans and Seattle areas',
    );
    expect(
      records['Marine 1022']!.licensee,
      'Coast Guard Liaison and Maritime Safety Information Broadcasts',
    );
  });

  test('bundled terms omit voluntary support and keep section references', () {
    final text = File(Terms.termsAsset).readAsStringSync();
    final sections = RegExp(
      r'^\*\*(\d+)\. ',
      multiLine: true,
    ).allMatches(text).map((m) => int.parse(m.group(1)!)).toList();
    expect(sections, List.generate(16, (i) => i + 1));
    expect(text.toLowerCase(), isNot(contains('voluntary support')));
    expect(text.toLowerCase(), isNot(contains('donation')));
    expect(text, contains('**10. Open-source license and third-party data.**'));
    expect(text, contains('open-source license in section 10.'));
    expect(text, contains('Sections 8, 9, 10, and 15 survive'));
    expect(text, contains('**12. Copyright and data concerns.**'));
    expect(text, contains('**13. Ending use.**'));
    expect(text, contains('**16. App stores.**'));
    expect(text, contains('Effective date: December 30, 2026'));
    expect(Terms.currentVersion, '2026-12-30');
    for (final m in RegExp(
      r'\bsections?\s+(\d+)',
      caseSensitive: false,
    ).allMatches(text)) {
      expect(sections, contains(int.parse(m.group(1)!)));
    }
  });
}
