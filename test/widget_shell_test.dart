import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/features/presets/presets_page.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/test_assets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  // The wave gradient animates continuously, so existing flows run with
  // reduced motion and pumpAndSettle can settle. Animation itself is covered
  // in ui_polish_test.dart.
  setUp(() {
    TestWidgetsFlutterBinding
        .instance
        .platformDispatcher
        .accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
  });
  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
  });

  testWidgets('shell shows explore list and bottom navigation', (tester) async {
    final root = Directory.systemTemp.createTempSync('radio_atlas_widget');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final db = AppDatabase.memory();
    final services = await realServices(db, root);
    final controller = AppController(services);
    await controller.init();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: controller,
        child: const RadioAtlasApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Explore'), findsWidgets);
    expect(find.text('Map'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.textContaining('Hz'), findsWidgets);

    await tester.tap(find.text('Offline'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Storage'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Strict Offline Mode (Zero API Calls)'), findsOneWidget);
    expect(find.text('APPEARANCE'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Radio preset generator'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Radio preset generator'), findsOneWidget);

    db.close();
  });

  testWidgets('preset generator previews channels offline', (tester) async {
    final root = Directory.systemTemp.createTempSync(
      'radio_atlas_preset_widget',
    );
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final db = AppDatabase.memory();
    final services = await realServices(db, root);
    final controller = AppController(services);
    await controller.init();
    controller.generatePreset();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: controller,
        child: const MaterialApp(home: PresetsPage()),
      ),
    );
    await tester.pump();
    expect(find.text('Radio Presets'), findsOneWidget);
    // The preview summary sits below the option panels on the redesigned page.
    for (
      var i = 0;
      i < 8 && find.textContaining('channels · skipped').evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pump();
    }
    expect(find.textContaining('channels'), findsWidgets);
    db.close();
  });

  testWidgets('packs, region picker and map style work with real data', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync(
      'radio_atlas_region_widget',
    );
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final db = AppDatabase.memory();
    final controller = AppController(await realServices(db, root));
    await controller.init();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: controller,
        child: const RadioAtlasApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const ValueKey('filters-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-state')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'delaw');
    await tester.pump();
    await tester.tap(find.text('Delaware'));
    await tester.pumpAndSettle();
    expect(controller.filter.states, ['DE']);
    await tester.tap(find.byKey(const ValueKey('pick-done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-county')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sussex County'));
    await tester.pumpAndSettle();
    expect(controller.filter.counties, ['10005']);
    await tester.tap(find.byKey(const ValueKey('pick-done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filters-done')));
    await tester.pumpAndSettle();
    expect(
      controller.total,
      controller.selectedCounty!.recordCount +
          controller.services.index.nationalCount,
    );

    await tester.tap(find.text('Map'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The camera jumped to Sussex County, Delaware.
    expect(controller.mapCenter!.latitude, closeTo(38.7, 0.3));
    expect(controller.mapCenter!.longitude, closeTo(-75.4, 0.4));
    // Topo remains the default until a style is picked.
    expect(controller.mapStyle.name, 'topo');
    expect(find.textContaining('USGS'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.layers));
    await tester.pumpAndSettle();
    for (final removed in ['Street', 'Dark', 'Satellite']) {
      expect(find.text(removed), findsNothing);
    }
    final topoItem = find.ancestor(
      of: find.text('Topo'),
      matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
    );
    expect(topoItem, findsOneWidget);
    // The text inside the menu item does not itself receive hit tests.
    await tester.tap(topoItem);
    await tester.pumpAndSettle();
    expect(controller.mapStyle.name, 'topo');
    expect(find.textContaining('USGS The National Map'), findsOneWidget);

    await tester.tap(find.text('Offline'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField).last, 'lancaster, pa');
    await tester.pump();
    expect(find.text('Lancaster County, PA'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    db.close();
  });
}
