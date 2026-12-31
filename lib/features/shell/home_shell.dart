import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/wave_background.dart';
import '../explore/explore_page.dart';
import '../map/map_page.dart';
import '../packs/packs_page.dart';
import '../presets/presets_page.dart';
import '../settings/settings_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int index = context.read<AppController>().lastTab.clamp(0, 4);

  @override
  Widget build(BuildContext context) {
    final offline = context.watch<AppController>().strictOffline;
    final pages = const [ExplorePage(), MapPage(), PresetsPage(), PacksPage(), SettingsPage()];
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      // Explore and Map don't shrink for the keyboard; their Filters sheet
      // handles its own keyboard insets.
      resizeToAvoidBottomInset: index > 1,
      body: Column(
        children: [
          if (offline)
            DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF3D2A00), Color(0xFF2A2240)],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.cloud_off, size: 18, color: AppTheme.amber),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text('Strict Offline Mode · zero API calls'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: AnimatedSwitcher(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.012),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: KeyedSubtree(key: ValueKey(index), child: pages[index]),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _AtlasNavBar(
        index: index,
        onSelected: (value) {
          context.read<AppController>().setLastTab(value);
          setState(() => index = value);
        },
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Bottom navigation with a gradient pill behind the selected destination.
class _AtlasNavBar extends StatelessWidget {
  const _AtlasNavBar({required this.index, required this.onSelected});

  final int index;
  final ValueChanged<int> onSelected;

  static const _items = [
    _NavItem(Icons.explore_outlined, Icons.explore_rounded, 'Explore'),
    _NavItem(Icons.map_outlined, Icons.map_rounded, 'Map'),
    _NavItem(Icons.radio_outlined, Icons.radio_rounded, 'Presets'),
    _NavItem(
      Icons.download_for_offline_outlined,
      Icons.download_for_offline_rounded,
      'Offline',
    ),
    _NavItem(Icons.tune_rounded, Icons.tune_rounded, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 240);
    final dark = AppTheme.palette.isDark;
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppTheme.glass.withValues(alpha: dark ? 0.78 : 0.74),
            border: Border(top: BorderSide(color: AppTheme.hairline)),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 72,
              child: Row(
                children: [
                  for (var i = 0; i < _items.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == index,
                        label: _items[i].label,
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: () => onSelected(i),
                          borderRadius: BorderRadius.circular(20),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AnimatedContainer(
                                duration: duration,
                                curve: Curves.easeOutCubic,
                                width: i == index ? 60 : 44,
                                height: 32,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(99),
                                  gradient: i == index
                                      ? AppTheme.accentGradient
                                      : null,
                                  boxShadow: i == index
                                      ? [
                                          BoxShadow(
                                            color: AppTheme.cyan.withValues(
                                              alpha: 0.35,
                                            ),
                                            blurRadius: 14,
                                            offset: const Offset(0, 3),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Icon(
                                  i == index
                                      ? _items[i].selectedIcon
                                      : _items[i].icon,
                                  size: 22,
                                  color: i == index
                                      ? AppTheme.onAccent
                                      : AppTheme.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: AnimatedDefaultTextStyle(
                                  duration: duration,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontFamily,
                                    fontSize: 10.5,
                                    fontWeight: i == index
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: i == index
                                        ? AppTheme.textPrimary
                                        : AppTheme.textSecondary,
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      _items[i].label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textScaler: MediaQuery.textScalerOf(context)
                                          .clamp(maxScaleFactor: 1.15),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Thin gradient hairline, reused as a decorative separator.
class GradientHairline extends StatelessWidget {
  const GradientHairline({super.key});

  @override
  Widget build(BuildContext context) => const SignalWaveLine(height: 10);
}
