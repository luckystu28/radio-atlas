import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:radio_atlas/app.dart';
import 'package:radio_atlas/app_controller.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/data/catalog/catalog_seeder.dart';
import 'package:radio_atlas/data/db/app_database.dart';
import 'package:radio_atlas/features/setup/startup.dart';
import 'package:radio_atlas/widgets/frequency_tile.dart';
import 'package:radio_atlas/widgets/wave_background.dart';

import 'helpers/test_assets.dart';

/// Set RADIO_ATLAS_SHOTS=/path to also write screenshot PNGs.
final String? shotsDir = Platform.environment['RADIO_ATLAS_SHOTS'];

Future<void> saveShot(WidgetTester tester, String name) async {
  if (shotsDir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('shot')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(shotsDir!).createSync(recursive: true);
    File('$shotsDir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Widget framed(Widget child) =>
    RepaintBoundary(key: const ValueKey('shot'), child: child);

void phone(
  WidgetTester tester, {
  Size size = const Size(412, 892),
  double textScale = 1,
}) {
  tester.view.physicalSize = size * 2.5;
  tester.view.devicePixelRatio = 2.5;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

Future<void> loadRealFonts() async {
  Future<void> load(String family, String path) async {
    final loader = FontLoader(family)
      ..addFont(
        Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
      );
    await loader.load();
  }

  await load('Inter', 'assets/fonts/Inter.ttf');
  await load('JetBrainsMono', 'assets/fonts/JetBrainsMono.ttf');

  const iconFont =
      'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  String? flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot == null || !File('$flutterRoot/$iconFont').existsSync()) {
    var dir = File(Platform.resolvedExecutable).parent;
    while (!File('${dir.path}/$iconFont').existsSync()) {
      final parent = dir.parent;
      if (parent.path == dir.path) {
        throw StateError(
          'Could not locate the Flutter SDK Material Icons font. Set FLUTTER_ROOT.',
        );
      }
      dir = parent;
    }
    flutterRoot = dir.path;
  }
  await load('MaterialIcons', '$flutterRoot/$iconFont');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadRealFonts);
  SharedPreferences.setMockInitialValues({});

  test('dark theme builds with bundled fonts and gradient palette', () {
    final theme = AppTheme.dark();
    expect(theme.useMaterial3, isTrue);
    expect(theme.brightness, Brightness.dark);
    expect(theme.textTheme.bodyMedium?.fontFamily, 'Inter');
    expect(theme.scaffoldBackgroundColor, AppTheme.background);
    expect(theme.colorScheme.primary, AppTheme.teal);
    expect(AppTheme.accentGradient.colors, [
      AppTheme.teal,
      AppTheme.cyan,
      AppTheme.violet,
    ]);
    expect(AppTheme.mono().fontFamily, 'JetBrainsMono');
  });

  testWidgets('wave background animates and honours reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: WaveGradientBackground(child: SizedBox(width: 300, height: 200)),
      ),
    );
    expect(find.byType(WaveGradientBackground), findsOneWidget);
    final paint = find.descendant(
      of: find.byType(WaveGradientBackground),
      matching: find.byType(CustomPaint),
    );
    dynamic painter() => tester.widget<CustomPaint>(paint.first).painter;
    expect(painter().still, isFalse);
    final before = painter().animation.value;
    await tester.pump(const Duration(seconds: 2));
    expect(painter().animation.value, isNot(before));
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const WaveGradientBackground(
            child: SizedBox(width: 300, height: 200),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(painter().still, isTrue);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('setup screen shows the logo and progress over waves', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      framed(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: SetupScreen(
            progress: const SeedProgress(
              0.62,
              'Loading Pennsylvania · 41 of 51 states',
            ),
            onRetry: () {},
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/logo/radio_atlas_logo.png'),
        tester.element(find.byType(SetupScreen)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Radio Atlas'), findsOneWidget);
    expect(find.text('62%'), findsOneWidget);
    expect(find.byType(WaveGradientBackground), findsOneWidget);
    await saveShot(tester, 'setup-unpack');

    await tester.pumpWidget(
      framed(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: SetupScreen(error: 'Not enough free storage', onRetry: () {}),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('main screens render, including narrow width and large text', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('radio_atlas_polish');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
    final db = AppDatabase.memory();
    final controller = AppController(
      await realServices(db, root, states: ['PA', 'DE']),
    );
    await controller.init();
    controller.setRegion(stateCode: 'PA');

    phone(tester);
    await tester.pumpWidget(
      framed(
        ChangeNotifierProvider.value(
          value: controller,
          child: const RadioAtlasApp(),
        ),
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/logo/radio_atlas_logo.png'),
        tester.element(find.byType(RadioAtlasApp)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Explore'), findsWidgets);
    expect(find.byType(FrequencyTile), findsWidgets);
    expect(tester.takeException(), isNull);
    await saveShot(tester, 'explore');

    await tester.tap(find.byType(FrequencyTile).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Channel details'.toUpperCase()), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    await saveShot(tester, 'detail-sheet');
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    await tester.tap(find.text('Offline'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Storage'), findsOneWidget);
    await saveShot(tester, 'offline-packs');

    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('APPEARANCE'), findsOneWidget);
    await saveShot(tester, 'settings');
    await tester.scrollUntilVisible(
      find.text('Radio preset generator'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Radio preset generator'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -1600));
    await tester.pump(const Duration(milliseconds: 300));
    await saveShot(tester, 'settings-about');

    await tester.tap(find.text('Explore'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Presets'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Radio Presets'), findsOneWidget);
    await saveShot(tester, 'presets');
    // Presets is a bottom-nav tab now (the Explore header shortcut was removed).
    await tester.tap(find.text('Explore'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // Small phone with large text: nothing should overflow.
    phone(tester, size: const Size(320, 640), textScale: 1.6);
    await tester.pumpWidget(
      framed(
        ChangeNotifierProvider.value(
          value: controller,
          child: const RadioAtlasApp(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    for (final tab in ['Offline', 'Settings', 'Explore']) {
      await tester.tap(find.text(tab));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tester.tap(find.byType(FrequencyTile).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull, reason: 'detail sheet');

    await tester.pumpWidget(const SizedBox());
    db.close();
  });
}
