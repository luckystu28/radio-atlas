import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app_controller.dart';
import 'core/theme/app_theme.dart';
import 'features/legal/terms.dart';
import 'features/setup/first_launch_setup_page.dart';
import 'features/shell/home_shell.dart';

class RadioAtlasApp extends StatefulWidget {
  const RadioAtlasApp({super.key});

  @override
  State<RadioAtlasApp> createState() => _RadioAtlasAppState();
}

class _RadioAtlasAppState extends State<RadioAtlasApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(context.read<AppController>().processDeferredWifiDownloads());
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(context.read<AppController>().saveLastView());
    }
  }

  @override
  void didChangePlatformBrightness() {
    final controller = context.read<AppController>();
    controller.setPlatformBrightness(
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final platform =
        MediaQuery.maybePlatformBrightnessOf(context) ??
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (platform != controller.platformBrightness) {
      // Apply without notifying during build.
      controller.platformBrightness = platform;
      controller.applyTheme();
    }
    final palette = controller.activePalette;
    AppTheme.apply(palette);
    return MaterialApp(
      title: 'Radio Atlas',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(palette),
      builder: (context, child) =>
          ThemePaletteScope(palette: palette, child: child!),
      home: TermsGate(
        child: controller.services.needsFirstLaunchSetup
            ? const FirstLaunchSetupPage()
            : const HomeShell(),
      ),
    );
  }
}

/// Rebuilds every descendant when the active palette changes, including
/// const widgets that read colours from [AppTheme] without depending on
/// the theme. Widget state (scroll positions, selected tab) is preserved.
class ThemePaletteScope extends StatefulWidget {
  const ThemePaletteScope({
    super.key,
    required this.palette,
    required this.child,
  });

  final AtlasPalette palette;
  final Widget child;

  @override
  State<ThemePaletteScope> createState() => _ThemePaletteScopeState();
}

class _ThemePaletteScopeState extends State<ThemePaletteScope> {
  @override
  void didUpdateWidget(ThemePaletteScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.palette, widget.palette)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        void visit(Element e) {
          e.markNeedsBuild();
          e.visitChildren(visit);
        }

        visit(context as Element);
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
