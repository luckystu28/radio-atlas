import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:radio_atlas/core/theme/app_theme.dart';
import 'package:radio_atlas/widgets/wave_background.dart';

class _RecordingCanvas extends TestRecordingCanvas {
  final paths = <Path>[];

  @override
  void drawPath(Path path, Paint paint) => paths.add(path);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    GlassShader.forceFallback = false;
    AppTheme.apply(AtlasThemeSpec.sunset.dark!);
  });

  test('fallback draws the same wave displacement as the shader', () {
    // The shader and this test share the approved Sample 2 amplitude.
    expect(glassWaveAmplitude, closeTo(0.10, 1e-9));

    for (final size in const [Size(412, 915), Size(120, 80), Size(1000, 300)]) {
      for (final value in [0.0, 0.17, 0.5, 0.83]) {
        for (final still in [false, true]) {
          final painter = FlutedGlassPainter(
            animation: AlwaysStoppedAnimation<double>(value),
            palette: AtlasThemeSpec.sunset.dark!,
            intensity: 1,
            still: still,
            scrim: false,
          );
          final canvas = _RecordingCanvas();
          painter.paint(canvas, size);
          expect(canvas.paths, isNotEmpty);

          final ridge = ridgeWidthFor(size.width);
          final phase = still ? 0.0 : value * 2 * math.pi;
          final aspect = (size.height / size.width).clamp(0.35, 2.4);
          final a = glassWaveAmplitude * (1.0 + 0.7 * aspect);
          final rows = math.max(8, (size.height / 6).ceil());
          final displacements = <double>[];
          for (var r = 0; r <= rows; r++) {
            final y = r / rows;
            final d = a * math.sin(2 * math.pi * y * 1.35 + 0.9 + phase) +
                0.32 * a * math.sin(2 * math.pi * y * 2.7 - 0.4 + 0.5 * phase) +
                0.15 * math.sin(phase * 0.7);
            displacements.add(d * ridge);
          }
          final minD = displacements.reduce(math.min);
          final maxD = displacements.reduce(math.max);

          // Every drawn strip must span exactly the range produced by the
          // shader's displacement, including the small overlap between strips.
          const strips = 24;
          final first = ((-(ridge * 0.10 * 1.5 + 2)) / ridge).floor() - 1;
          for (var i = 0; i < canvas.paths.length; i++) {
            final base = (first + i / strips) * ridge;
            final bounds = canvas.paths[i].getBounds();
            expect(bounds.left, closeTo(base - maxD - 0.3, 0.01),
                reason: '$size value=$value still=$still strip=$i');
            expect(bounds.right, closeTo(base + ridge / strips - minD + 0.3, 0.01),
                reason: '$size value=$value still=$still strip=$i');
          }
        }
      }
    }
  });

  for (final fallback in [false, true]) {
    testWidgets('waves pause while inactive and resume when resumed (fallback: $fallback)', (tester) async {
      await GlassShader.load();
      GlassShader.forceFallback = fallback;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));

      await tester.pumpWidget(const MaterialApp(
        home: WaveGradientBackground(child: SizedBox(width: 300, height: 200)),
      ));
      await tester.pump();

      GlassWave wave() => tester.widget<GlassWave>(find.byType(GlassWave));

      Future<void> expectRunning() async {
        expect(wave().still, isFalse);
        final before = wave().animation.value;
        await tester.pump(const Duration(seconds: 1));
        expect(wave().animation.value, isNot(before));
      }

      Future<void> expectPaused() async {
        expect(wave().still, isTrue);
        final before = wave().animation.value;
        await tester.pump(const Duration(seconds: 1));
        expect(wave().animation.value, before);
        expect((wave().animation as AnimationController).isAnimating, isFalse);
      }

      await expectRunning();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      await expectPaused();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await expectRunning();

      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect((wave().animation as AnimationController).isAnimating, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      await expectPaused();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await expectRunning();

      // A wave first built while the app is inactive must also stay paused.
      await tester.pumpWidget(const SizedBox());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpWidget(const MaterialApp(
        home: WaveGradientBackground(child: SizedBox(width: 300, height: 200)),
      ));
      await tester.pump();
      await expectPaused();
      await tester.pumpWidget(const SizedBox());
    });
  }
}
