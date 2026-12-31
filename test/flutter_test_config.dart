import 'dart:async';
import 'dart:io';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:radio_atlas/features/legal/terms.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Preserve existing tests that exercise screens after initial setup.
  // terms_and_maps_test.dart enables the real gate and tests it directly.
  Terms.debugBypassInTests = true;
  final version = File('pubspec.yaml')
      .readAsLinesSync()
      .firstWhere((line) => line.startsWith('version:'))
      .split(':')
      .last
      .trim()
      .split('+');
  PackageInfo.setMockInitialValues(
    appName: 'Radio Atlas',
    packageName: 'com.radioatlas.radio_atlas',
    version: version.first,
    buildNumber: version.length > 1 ? version[1] : '',
    buildSignature: '',
  );
  await testMain();
}
