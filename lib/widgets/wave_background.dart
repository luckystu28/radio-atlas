import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// Slowly drifting, layered sine-wave gradient used behind headers, the
/// Explore hero and the first-launch setup screen.
///
/// The painter sits in its own [RepaintBoundary] and repaints at a modest
/// frame rate. When the platform asks for reduced motion
/// ([MediaQuery.disableAnimations]) the waves are drawn once and stay still.
class WaveGradientBackground extends StatefulWidget {
  const WaveGradientBackground({
    super.key,
    this.child,
    this.intensity = 1.0,
    this.showBase = true,
    this.waveAlignment = 0.62,
    this.animate = true,
  });

  final Widget? child;

  /// 0..1 multiplier for the wave opacity.
  final double intensity;

  /// Paint the navy hero gradient underneath the waves.
  final bool showBase;

  /// Vertical position of the wave band, 0 = top, 1 = bottom.
  final double waveAlignment;

  final bool animate;

  @override
  State<WaveGradientBackground> createState() => _WaveGradientBackgroundState();
}

class _WaveGradientBackgroundState extends State<WaveGradientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  @override
  void dispose() {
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
    final run = widget.animate && !reduceMotion && TickerMode.valuesOf(context).enabled;
    _sync(run);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: WavePainter(
                animation: _controller,
                intensity: widget.intensity,
                showBase: widget.showBase,
                waveAlignment: widget.waveAlignment,
                still: !run,
              ),
            ),
          ),
        ),
        if (widget.child != null) widget.child!,
      ],
    );
  }
}

class _WaveLayer {
  const _WaveLayer({
    required this.amplitude,
    required this.wavelengths,
    required this.speed,
    required this.phase,
    required this.offset,
    required this.colors,
    required this.opacity,
  });

  final double amplitude;
  final double wavelengths;
  final double speed;
  final double phase;
  final double offset;
  final List<Color> colors;
  final double opacity;
}

class WavePainter extends CustomPainter {
  WavePainter({
    required this.animation,
    required this.intensity,
    required this.showBase,
    required this.waveAlignment,
    required this.still,
  }) : super(repaint: still ? null : animation);

  final Animation<double> animation;
  final double intensity;
  final bool showBase;
  final double waveAlignment;
  final bool still;

  static const _layers = [
    _WaveLayer(
      amplitude: 0.16,
      wavelengths: 1.1,
      speed: 1,
      phase: 0.0,
      offset: -0.10,
      colors: [AppTheme.violet, AppTheme.blue],
      opacity: 0.30,
    ),
    _WaveLayer(
      amplitude: 0.13,
      wavelengths: 1.5,
      speed: -1,
      phase: 1.7,
      offset: 0.02,
      colors: [AppTheme.blue, AppTheme.cyan],
      opacity: 0.30,
    ),
    _WaveLayer(
      amplitude: 0.10,
      wavelengths: 2.1,
      speed: 2,
      phase: 3.1,
      offset: 0.14,
      colors: [AppTheme.cyan, AppTheme.teal],
      opacity: 0.26,
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    if (showBase) {
      canvas.drawRect(rect, Paint()..shader = AppTheme.heroGradient.createShader(rect));
      // Soft glow behind the wave band.
      final glowCenter = Offset(size.width * 0.3, size.height * waveAlignment);
      canvas.drawCircle(
        glowCenter,
        size.width * 0.55,
        Paint()
          ..shader = ui.Gradient.radial(glowCenter, size.width * 0.55, [
            AppTheme.cyan.withValues(alpha: 0.16 * intensity),
            AppTheme.cyan.withValues(alpha: 0),
          ]),
      );
    }

    final t = still ? 0.18 : animation.value;
    final band = size.height * waveAlignment;
    for (final layer in _layers) {
      final path = Path();
      final amp = size.height * layer.amplitude;
      final phase = layer.phase + t * 2 * math.pi * layer.speed;
      final baseY = band + size.height * layer.offset;
      path.moveTo(0, size.height);
      const steps = 48;
      for (var i = 0; i <= steps; i++) {
        final x = size.width * i / steps;
        final k = 2 * math.pi * layer.wavelengths * i / steps;
        final y = baseY +
            math.sin(k + phase) * amp +
            math.sin(k * 0.5 - phase * 0.7) * amp * 0.35;
        path.lineTo(x, y);
      }
      path.lineTo(size.width, size.height);
      path.close();
      final shaderRect = Rect.fromLTWH(0, baseY - amp, size.width, size.height - baseY + amp);
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            shaderRect.topLeft,
            shaderRect.bottomRight,
            [
              layer.colors[0].withValues(alpha: layer.opacity * intensity),
              layer.colors[1].withValues(alpha: layer.opacity * intensity * 0.25),
            ],
          ),
      );
      // Thin crest line for a crisp "signal" edge.
      final crest = Path();
      for (var i = 0; i <= steps; i++) {
        final x = size.width * i / steps;
        final k = 2 * math.pi * layer.wavelengths * i / steps;
        final y = baseY +
            math.sin(k + phase) * amp +
            math.sin(k * 0.5 - phase * 0.7) * amp * 0.35;
        if (i == 0) {
          crest.moveTo(x, y);
        } else {
          crest.lineTo(x, y);
        }
      }
      canvas.drawPath(
        crest,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..shader = ui.Gradient.linear(Offset.zero, Offset(size.width, 0), [
            layer.colors[0].withValues(alpha: 0.55 * intensity),
            layer.colors[1].withValues(alpha: 0.35 * intensity),
          ]),
      );
    }
  }

  @override
  bool shouldRepaint(WavePainter oldDelegate) =>
      oldDelegate.intensity != intensity ||
      oldDelegate.showBase != showBase ||
      oldDelegate.waveAlignment != waveAlignment ||
      oldDelegate.still != still;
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
