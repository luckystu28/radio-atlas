import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
import 'wave_background.dart';

/// The Radio Atlas logo image (rounded-square app icon artwork).
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 36, this.glow = false});

  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.225),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: AppTheme.cyan.withValues(alpha: 0.35),
                  blurRadius: size * 0.45,
                  spreadRadius: size * 0.02,
                ),
                BoxShadow(
                  color: AppTheme.violet.withValues(alpha: 0.22),
                  blurRadius: size * 0.8,
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.225),
        child: Image.asset(
          'assets/logo/radio_atlas_logo.png',
          width: size,
          height: size,
          filterQuality: FilterQuality.medium,
          semanticLabel: 'Radio Atlas logo',
        ),
      ),
    );
  }
}

/// App bar with a subtle animated wave gradient behind the title.
class WaveAppBar extends StatelessWidget implements PreferredSizeWidget {
  const WaveAppBar({
    super.key,
    required this.title,
    this.actions,
    this.leading,
    this.showLogo = false,
    this.intensity = 0.75,
    this.bottom,
  });

  final String title;
  final List<Widget>? actions;
  final Widget? leading;
  final bool showLogo;
  final double intensity;
  final PreferredSizeWidget? bottom;

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      leading: leading,
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showLogo) ...[
            const AppLogo(size: 30),
            const SizedBox(width: 10),
          ],
          Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
      actions: actions,
      bottom: bottom,
      flexibleSpace: ClipRect(
        child: WaveGradientBackground(intensity: intensity, waveAlignment: 0.7),
      ),
    );
  }
}

/// Primary call-to-action with the accent gradient.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.expand = false,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final radius = BorderRadius.circular(AppTheme.radiusMd);
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: AppTheme.onAccent),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppTheme.onAccent,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    );
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: AppTheme.accentGradient,
          borderRadius: radius,
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: AppTheme.cyan.withValues(alpha: 0.28),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(borderRadius: radius, onTap: onPressed, child: child),
        ),
      ),
    );
  }
}

/// Card with a hairline gradient border.
class GlowCard extends StatelessWidget {
  const GlowCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
    this.gradientBorder = true,
    this.frosted = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final bool gradientBorder;

  /// Blur and tint the backdrop, for cards that sit over the glass waves.
  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppTheme.radiusLg);
    return Container(
      margin: margin,
      padding: const EdgeInsets.all(1.2),
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: gradientBorder
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppTheme.teal.withValues(alpha: 0.55),
                  AppTheme.cyan.withValues(alpha: 0.18),
                  AppTheme.violet.withValues(alpha: 0.45),
                ],
              )
            : null,
        color: gradientBorder ? null : AppTheme.outline,
      ),
      child: frosted
          ? GlassPanel(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg - 1),
              padding: padding,
              opacity: AppTheme.palette.isDark ? 0.66 : 0.7,
              child: child,
            )
          : Container(
              padding: padding,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg - 1),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppTheme.cardTop, AppTheme.cardBottom],
                ),
              ),
              child: child,
            ),
    );
  }
}

/// Small uppercase section label.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(4, 20, 4, 8)});

  final String text;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          color: AppTheme.textSecondary,
        ),
      ),
    );
  }
}

/// Coloured pill for a service category or mode.
class ServiceChip extends StatelessWidget {
  const ServiceChip({super.key, required this.label, required this.color, this.icon});

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.38)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Friendly empty / error placeholder.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: AppTheme.accentGradientSoft,
                border: Border.all(color: AppTheme.cyan.withValues(alpha: 0.25)),
              ),
              child: Icon(icon, size: 32, color: AppTheme.teal),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            ],
            const SizedBox(height: 12),
            const SizedBox(width: 160, child: SignalWaveLine(height: 12, opacity: 0.7)),
            if (action != null) ...[const SizedBox(height: 12), action!],
          ],
        ),
      ),
    );
  }
}

/// Gradient linear progress bar.
class GradientProgressBar extends StatelessWidget {
  const GradientProgressBar({super.key, required this.value, this.height = 8});

  /// Null for an indeterminate bar.
  final double? value;
  final double height;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(height);
    if (value == null) {
      return ClipRRect(
        borderRadius: radius,
        child: LinearProgressIndicator(minHeight: height),
      );
    }
    final v = value!.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: radius,
      child: Container(
        height: height,
        color: AppTheme.track,
        alignment: Alignment.centerLeft,
        child: AnimatedFractionallySizedBox(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          widthFactor: v == 0 ? 0.0001 : v,
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: AppTheme.accentGradient, borderRadius: radius),
          ),
        ),
      ),
    );
  }
}

/// Frosted-glass panel: blurs whatever is painted behind it and lays a
/// translucent tint with a hairline glass edge on top.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(AppTheme.radiusLg)),
    this.blur = 18,
    this.opacity = 0.62,
    this.padding = EdgeInsets.zero,
    this.tint,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blur;
  final double opacity;
  final EdgeInsetsGeometry padding;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final dark = AppTheme.palette.isDark;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                (tint ?? AppTheme.glass).withValues(alpha: opacity),
                (tint ?? AppTheme.glass).withValues(alpha: opacity * 0.82),
              ],
            ),
            border: Border.all(
              color: dark ? Colors.white.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.75),
            ),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}
