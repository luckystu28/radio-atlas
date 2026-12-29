import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';

import '../../app.dart';
import '../../app_controller.dart';
import '../../app_services.dart';
import '../../core/theme/app_theme.dart';
import '../../data/catalog/catalog_seeder.dart';
import '../../widgets/ui_kit.dart';
import '../../widgets/wave_background.dart';

/// Opens the database, loading the nationwide catalog the first time.
class Startup extends StatefulWidget {
  const Startup({super.key});

  @override
  State<Startup> createState() => _StartupState();
}

class _StartupState extends State<Startup> {
  AppController? _controller;
  SeedProgress? _progress;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAppearance();
    _start();
  }

  /// Shows the saved theme while the offline catalog is being prepared.
  Future<void> _loadAppearance() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final spec = AtlasThemeSpec.byId(prefs.getString('theme_id'));
      final pref = BrightnessPreference.byName(prefs.getString('brightness_pref'));
      final platform = WidgetsBinding.instance.platformDispatcher.platformBrightness;
      AppTheme.apply(spec.resolve(resolveBrightness(spec, pref, platform)));
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      final services = await AppServices.bootstrap(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      final controller = AppController(services);
      await controller.init();
      if (mounted) setState(() => _controller = controller);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller != null) {
      return ChangeNotifierProvider.value(value: controller, child: const RadioAtlasApp());
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(AppTheme.palette),
      home: SetupScreen(progress: _progress, error: _error, onRetry: _start),
    );
  }
}

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key, this.progress, this.error, required this.onRetry});

  final SeedProgress? progress;
  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final fraction = progress?.fraction;
    return Scaffold(
      body: WaveGradientBackground(
        waveAlignment: 0.7,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AppLogo(size: 112, glow: true),
                    const SizedBox(height: 22),
                    ShaderMask(
                      shaderCallback: (bounds) => AppTheme.accentGradient.createShader(bounds),
                      blendMode: BlendMode.srcIn,
                      child: Text(
                        'Radio Atlas',
                        style: text.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Offline US radio frequencies by state and county',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 28),
                    GlowCard(
                      frosted: true,
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (error != null) ...[
                            Row(
                              children: [
                                Icon(Icons.error_outline_rounded, color: AppTheme.danger),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text('Setup did not finish.', style: text.titleMedium),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              error!,
                              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                            ),
                            const SizedBox(height: 16),
                            GradientButton(onPressed: onRetry, label: 'Try again', icon: Icons.refresh_rounded),
                          ] else if (progress != null) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: Text('Preparing offline catalog', style: text.titleMedium),
                                ),
                                if (fraction != null)
                                  Text(
                                    '${(fraction * 100).clamp(0, 100).round()}%',
                                    style: AppTheme.mono(size: 14, color: AppTheme.teal),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            GradientProgressBar(value: fraction),
                            const SizedBox(height: 12),
                            Text(progress!.message, style: TextStyle(color: AppTheme.textPrimary)),
                            const SizedBox(height: 6),
                            Text(
                              'Setting up every state and county for offline use. This runs once.',
                              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                            ),
                          ] else ...[
                            Row(
                              children: [
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2.2),
                                ),
                                const SizedBox(width: 12),
                                Expanded(child: Text('Opening offline database', style: text.titleMedium)),
                              ],
                            ),
                            const SizedBox(height: 12),
                            const GradientProgressBar(value: null),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ServiceChip(label: '50 states + DC', color: AppTheme.teal, icon: Icons.flag_outlined),
                        ServiceChip(label: '3,143 counties', color: AppTheme.cyan, icon: Icons.location_city_outlined),
                        ServiceChip(label: 'Works offline', color: AppTheme.violet, icon: Icons.cloud_off_outlined),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
