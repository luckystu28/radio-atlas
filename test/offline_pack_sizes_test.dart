import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/core/formatters.dart';
import 'package:radio_atlas/data/catalog/state_pack_downloader.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/features/packs/packs_page.dart';

import 'helpers/test_assets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Offline tab shows download sizes for states not downloaded', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);

    final root = Directory.systemTemp.createTempSync('ra_offline_sizes_');
    final db = AppDatabase.memory();
    addTearDown(() {
      db.close();
      root.deleteSync(recursive: true);
    });
    final services = await realServices(db, root, states: const ['DE']);
    final c = AppController(services);
    await c.init();

    Future<void> pump() async {
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: c,
          child: const MaterialApp(home: PacksPage()),
        ),
      );
      await tester.pump();
    }

    Finder cardText(String code) => find.descendant(
      of: find.byKey(PageStorageKey('state-$code')),
      matching: find.byType(Text),
    );
    List<String> texts(String code) => tester
        .widgetList<Text>(cardText(code))
        .map((w) => w.data ?? '')
        .toList();

    await pump();
    final estimate = services.index.stateByCode('AL')!.downloadBytes;
    expect(estimate, greaterThan(0));
    expect(
      texts('AL')
          .any((t) => t.contains('Not downloaded · ~${formatBytes(estimate)}')),
      isTrue,
      reason: texts('AL').join(' | '),
    );
    expect(texts('AL').any((t) => t.contains('0 B')), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    services.downloader.lastManifest = CatalogManifest.fromJson({
      'catalog_version': '2027.01.01',
      'states': {
        'AL': {'size': 2 * 1024 * 1024},
      },
    });
    await pump();
    expect(
      texts('AL').any((t) => t.contains('Not downloaded · 2.0 MB download')),
      isTrue,
      reason: texts('AL').join(' | '),
    );

    await tester.tap(find.byKey(const PageStorageKey('state-AL')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.textContaining('Not downloaded · 2.0 MB download'),
      findsWidgets,
    );
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            RegExp(r'(^|[^0-9.])0 B').hasMatch(w.data ?? '') &&
            (w.data ?? '').contains('counties'),
      ),
      findsNothing,
    );

    await tester.enterText(find.byType(TextField), 'Alaska');
    await tester.pump();
    final alaska = services.index.stateByCode('AK')!.downloadBytes;
    expect(
      find.textContaining('Not downloaded · ~${formatBytes(alaska)}'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();

    await tester.pumpWidget(const SizedBox.shrink());
    const downloaderKey = 'DE';
    final de = c.packs.firstWhere((p) => p.packId == 'state-$downloaderKey');
    expect(de.actualBytes, greaterThan(0));
  });
}
