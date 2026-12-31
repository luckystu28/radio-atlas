import 'dart:async';

import 'package:radio_atlas/features/legal/terms.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Preserve existing tests that exercise screens after initial setup.
  // terms_and_maps_test.dart enables the real gate and tests it directly.
  Terms.debugBypassInTests = true;
  await testMain();
}
