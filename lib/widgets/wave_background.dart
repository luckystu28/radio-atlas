import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';

/// Loads the fluted-glass fragment shader once. If the shader cannot be
/// loaded (for example on an unsupported backend) the widgets fall back to a
/// CustomPainter that draws the same ridges.
class GlassShader {
  GlassShader._();

  static ui.FragmentProgram? program;
  static bool _tried = false;

  /// Set to true in tests that want to exercise the painter fallback.
  static bool forceFallback = false;

  static Future<void> load() async {
    if (_tried) return;
    _tried = true;
    try {
      program = await ui.FragmentProgram.fromAsset('shaders/fluted_glass.frag');
    } catch (e) {
      debugPrint('Fluted glass shader unavailable, using painter fallback: $e');
      program = null;
    }
  }

  static bool get available => program != null && !forceFallback;
}

/// Slowly drifting fluted-glass wave gradient used behind headers, the
/// Explore hero, the detail sheet top, the About card and the setup screen.
///
/// The glass sits in its own [RepaintBoundary]. When the platform asks for
/// reduced motion ([MediaQuery.disableAnimations]) or the app is in the
/// background, a single static frame is drawn.
class WaveGradientBackground extends StatefulWidget {
  const WaveGradientBackground({
    super.key,
    this.child,
    this.intensity = 1.0,
    this.showBase = true,
    this.waveAlignment = 0.62,
    this.animate = true,
    this.scrim = true,
    this.palette,
  });

  final Widget? child;

  /// 0..1. Lower values blend the glass toward the theme background.
  final double intensity;

  /// Kept for source compatibility with 1.2.0.
  final bool showBase;

  /// Kept for source compatibility with 1.2.0.
  final double waveAlignment;

  final bool animate;

  /// Lay a soft scrim over the glass so text on top stays legible.
  final bool scrim;

  /// Override the theme's glass palette (used by theme preview tiles).
  final AtlasPalette? palette;

  @override
  State<WaveGradientBackground> createState() => _WaveGradientBackgroundState();
}

class _WaveGradientBackgroundState extends State<WaveGradientBackground>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 36),
  );
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    if (!GlassShader.available) {
      GlassShader.load().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only animate while the app is active; inactive covers the notification
    // shade and the app switcher.
    final fg = state == AppLifecycleState.resumed;
    if (fg != _foreground && mounted) setState(() => _foreground = fg);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  void _sync(bool run) {
    if (run && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!run && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final run = widget.animate &&
        _foreground &&
        !reduceMotion &&
        TickerMode.valuesOf(context).enabled;
    _sync(run);
    final palette = widget.palette ?? AppTheme.palette;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: GlassWave(
              animation: _controller,
              palette: palette,
              intensity: widget.intensity,
              still: !run,
              scrim: widget.scrim,
            ),
          ),
        ),
        if (widget.child != null) widget.child!,
      ],
    );
  }
}

/// Paints the fluted glass, via shader when available.
class GlassWave extends StatelessWidget {
  const GlassWave({
    super.key,
    required this.animation,
    required this.palette,
    this.intensity = 1.0,
    this.still = false,
    this.scrim = true,
  });

  final Animation<double> animation;
  final AtlasPalette palette;
  final double intensity;
  final bool still;
  final bool scrim;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return CustomPaint(
      painter: GlassShader.available
          ? ShaderGlassPainter(
              program: GlassShader.program!,
              animation: animation,
              palette: palette,
              intensity: intensity,
              still: still,
              scrim: scrim,
              dpr: dpr,
            )
          : FlutedGlassPainter(
              animation: animation,
              palette: palette,
              intensity: intensity,
              still: still,
              scrim: scrim,
            ),
      child: const SizedBox.expand(),
    );
  }
}

/// Phase used for the static frame.
const double _stillPhase = 0.0;

double _phase(Animation<double> animation, bool still) =>
    still ? _stillPhase : animation.value * 2 * math.pi;

/// Wave amplitude shared by the shader and the painter fallback, in ridge widths.
const double glassWaveAmplitude = 0.10;

/// Ridge width in logical pixels: broad, gentle glass bands.
double ridgeWidthFor(double width) {
  // About 5-6 broad bands across a phone-width panel.
  final target = width / 5.5;
  return target.clamp(30.0, 100.0);
}

void _paintScrim(Canvas canvas, Size size, AtlasPalette palette) {
  final rect = Offset.zero & size;
  final scrim = palette.scrim;
  final dark = palette.isDark;
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(
        rect.topLeft,
        rect.bottomLeft,
        [
          scrim.withValues(alpha: dark ? 0.70 : 0.72),
          scrim.withValues(alpha: dark ? 0.60 : 0.62),
          scrim.withValues(alpha: dark ? 0.62 : 0.64),
        ],
        const [0, 0.55, 1],
      ),
  );
  // Left-weighted scrim: titles sit on the left.
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(
        rect.topLeft,
        rect.topRight,
        [
          scrim.withValues(alpha: dark ? 0.30 : 0.30),
          scrim.withValues(alpha: 0),
        ],
        const [0, 0.75],
      ),
  );
}

class ShaderGlassPainter extends CustomPainter {
  ShaderGlassPainter({
    required this.program,
    required this.animation,
    required this.palette,
    required this.intensity,
    required this.still,
    required this.scrim,
    required this.dpr,
  }) : super(repaint: still ? null : animation);

  final ui.FragmentProgram program;
  final Animation<double> animation;
  final AtlasPalette palette;
  final double intensity;
  final bool still;
  final bool scrim;
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final wave = palette.wave;
    final shader = program.fragmentShader();
    var i = 0;
    void f(double v) => shader.setFloat(i++, v);
    void c(Color color) {
      f(color.r);
      f(color.g);
      f(color.b);
    }

    f(size.width);
    f(size.height);
    f(_phase(animation, still));
    f(ridgeWidthFor(size.width));
    f(glassWaveAmplitude);
    f(dpr);
    f(wave.highlightStrength);
    f(wave.grooveStrength);
    final stops = wave.stops;
    f(stops.length.toDouble());
    c(wave.highlight);
    c(wave.groove);
    for (var s = 0; s < 16; s++) {
      c(stops[math.min(s, stops.length - 1)]);
    }
    canvas.drawRect(rect, Paint()..shader = shader);
    shader.dispose();

    if (intensity < 1) {
      canvas.drawRect(rect, Paint()..color = palette.background.withValues(alpha: (1 - intensity) * 0.6));
    }
    if (scrim) _paintScrim(canvas, size, palette);
  }

  @override
  bool shouldRepaint(ShaderGlassPainter old) =>
      old.palette != palette ||
      old.intensity != intensity ||
      old.still != still ||
      old.scrim != scrim ||
      old.dpr != dpr;
}

/// CPU fallback that draws the same fluted glass as vertical strips.
class FlutedGlassPainter extends CustomPainter {
  FlutedGlassPainter({
    required this.animation,
    required this.palette,
    required this.intensity,
    required this.still,
    required this.scrim,
  }) : super(repaint: still ? null : animation);

  final Animation<double> animation;
  final AtlasPalette palette;
  final double intensity;
  final bool still;
  final bool scrim;

  static Color _gradient(List<Color> stops, double t) {
    t = t.clamp(0.0, 1.0);
    final x = t * (stops.length - 1);
    final i = x.floor().clamp(0, stops.length - 2);
    var f = (x - i).clamp(0.0, 1.0);
    f = f * f * (3 - 2 * f);
    return Color.lerp(stops[i], stops[i + 1], f)!;
  }

  static double _disp(double y, double phase, double amp, double aspect) {
    final a = amp * (1.0 + 0.7 * aspect.clamp(0.35, 2.4));
    return a * math.sin(2 * math.pi * y * 1.35 + 0.9 + phase) +
        0.32 * a * math.sin(2 * math.pi * y * 2.7 - 0.4 + 0.5 * phase) +
        0.15 * math.sin(phase * 0.7);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final wave = palette.wave;
    final phase = _phase(animation, still);
    final ridge = ridgeWidthFor(size.width);
    final amp = ridge * glassWaveAmplitude; // gentle wave in px

    // Base gradient.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomLeft,
          [for (var i = 0; i < wave.stops.length; i++) wave.stops[i]],
          [for (var i = 0; i < wave.stops.length; i++) i / (wave.stops.length - 1)],
        ),
    );

    const strips = 24; // strips per ridge
    final step = ridge / strips;
    final rows = math.max(8, (size.height / 6).ceil());
    final paint = Paint()..style = PaintingStyle.fill;
    final maxDisp = amp * 1.5 + 2;
    final first = ((-maxDisp) / ridge).floor() - 1;
    final last = ((size.width + maxDisp) / ridge).ceil() + 1;
    for (var k = first; k <= last; k++) {
      for (var sIdx = 0; sIdx < strips; sIdx++) {
        final f = (sIdx + 0.5) / strips;
        final s = 2 * f - 1;
        final nz = math.sqrt(math.max(1 - s * s, 0.02));
        final lam = (-s * 0.75 + nz * 0.66).clamp(0.0, 1.0);
        final shade = 0.42 + 0.70 * lam;
        final h = 1 / math.sqrt(0.6 * 0.6 + 1.8 * 1.8);
        final spec = math.pow((s * -0.6 * h + nz * 1.8 * h).clamp(0.0, 1.0), 10).toDouble();
        final groove = math.pow(((s.abs() - 0.45) / 0.55).clamp(0.0, 1.0), 1.5).toDouble();
        final rim = math.exp(-math.pow((f - 0.80) / 0.07, 2)).toDouble();

        final path = Path();
        final left = <Offset>[];
        final right = <Offset>[];
        for (var r = 0; r <= rows; r++) {
          final py = size.height * r / rows;
          final yn = py / size.height;
          final d = _disp(yn, phase, amp / ridge, size.height / size.width) * ridge;
          final x0 = (k + sIdx / strips) * ridge - d;
          final x1 = (k + (sIdx + 1) / strips) * ridge - d;
          left.add(Offset(x0 - 0.3, py));
          right.add(Offset(x1 + 0.3, py));
        }
        path.addPolygon([...left, ...right.reversed], true);

        // Colour varies down the strip; approximate with a vertical gradient
        // sampled at a few rows.
        final colors = <Color>[];
        for (var r = 0; r <= 6; r++) {
          final base = _gradient(wave.stops, r / 6);
          final lum = base.computeLuminance();
          var col = Color.lerp(Colors.black, base, shade)!;
          final hiCol = Color.lerp(base, wave.highlight, 0.5)!;
          final strength = (1.0 - 0.25 * lum) * wave.highlightStrength;
          col = Color.lerp(col, hiCol, (spec * strength).clamp(0.0, 1.0))!;
          col = Color.lerp(col, Color.lerp(Colors.black, wave.groove, 0.1)!, (groove * 0.72 * wave.grooveStrength).clamp(0.0, 1.0))!;
          col = Color.lerp(col, hiCol, (rim * 0.22 * (0.4 + 0.6 * lum) * wave.highlightStrength).clamp(0.0, 1.0))!;
          col = Color.lerp(col, Color.lerp(Colors.black, base, 0.92)!, 0.06)!;
          // Keep the theme gradient and retain only a soft trace of the ridges.
          col = Color.lerp(base, col, 0.18)!;
          colors.add(col);
        }
        paint.shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomLeft,
          colors,
          [for (var r = 0; r <= 6; r++) r / 6],
        );
        canvas.drawPath(path, paint);
      }
    }
    // silence unused
    assert(step > 0);

    if (intensity < 1) {
      canvas.drawRect(rect, Paint()..color = palette.background.withValues(alpha: (1 - intensity) * 0.6));
    }
    if (scrim) _paintScrim(canvas, size, palette);
  }

  @override
  bool shouldRepaint(FlutedGlassPainter old) =>
      old.palette != palette || old.intensity != intensity || old.still != still || old.scrim != scrim;
}

/// A small static "signal wave" line used as a decorative divider / motif.
class SignalWaveLine extends StatelessWidget {
  const SignalWaveLine({super.key, this.height = 14, this.opacity = 0.9, this.cycles = 3});

  final double height;
  final double opacity;
  final double cycles;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _SignalLinePainter(opacity, cycles)),
    );
  }
}

class _SignalLinePainter extends CustomPainter {
  _SignalLinePainter(this.opacity, this.cycles);
  final double opacity;
  final double cycles;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    const steps = 60;
    for (var i = 0; i <= steps; i++) {
      final x = size.width * i / steps;
      final envelope = math.sin(math.pi * i / steps); // fade at both ends
      final y = size.height / 2 + math.sin(2 * math.pi * cycles * i / steps) * size.height * 0.38 * envelope;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(Offset.zero, Offset(size.width, 0), [
          AppTheme.teal.withValues(alpha: 0),
          AppTheme.cyan.withValues(alpha: opacity),
          AppTheme.violet.withValues(alpha: opacity),
          AppTheme.violet.withValues(alpha: 0),
        ], const [0, 0.3, 0.7, 1]),
    );
  }

  @override
  bool shouldRepaint(_SignalLinePainter oldDelegate) =>
      oldDelegate.opacity != opacity || oldDelegate.cycles != cycles;
}
