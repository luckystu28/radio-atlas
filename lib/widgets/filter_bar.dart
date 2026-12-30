import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_controller.dart';
import '../core/theme/app_theme.dart';
import '../data/models/query_filter.dart';

/// Compact dropdown / filter-menu bar replacing the old horizontal pill strip.
///
/// Shared by Explore and Map so filter state stays in sync via [AppController].
class AtlasFilterBar extends StatelessWidget {
  const AtlasFilterBar({
    super.key,
    this.showFavorites = true,
    this.showReceivable = true,
    this.showNationwide = false,
    this.dense = false,
  });

  final bool showFavorites;
  final bool showReceivable;
  final bool showNationwide;
  final bool dense;

  static const services = [
    'Public Safety',
    'Amateur/Ham',
    'Broadcast FM/AM',
    'GMRS/FRS',
    'Aviation',
    'Marine',
    'NOAA Weather',
    'Business/Industrial',
    'CB/MURS',
  ];

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final filter = controller.filter;
    final count = filter.activeFilterCount;

    return Padding(
      padding: EdgeInsets.fromLTRB(8, dense ? 2 : 6, 8, dense ? 2 : 6),
      child: Material(
        key: const ValueKey('atlas-filter-bar'),
        color: AppTheme.card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          side: BorderSide(color: AppTheme.hairline),
        ),
        child: SizedBox(
          height: dense ? 40 : 44,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
              if (count > 0) ...[
                Center(
                  child: Container(
                    key: const ValueKey('filter-count-badge'),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      gradient: AppTheme.accentGradient,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.onAccent,
                      ),
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey('filter-reset'),
                  onPressed: () => controller.updateFilter(filter.resetFilters()),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.teal,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Reset'),
                ),
              ],
              _ServiceDropdown(filter: filter, controller: controller),
              const SizedBox(width: 6),
              _RepeaterDropdown(filter: filter, controller: controller),
              const SizedBox(width: 6),
              _FrequencyRangeButton(filter: filter, controller: controller),
              const SizedBox(width: 6),
              _HardwareDropdown(filter: filter, controller: controller),
              const SizedBox(width: 6),
              _SignalModeDropdown(filter: filter, controller: controller),
              if (showFavorites) ...[
                const SizedBox(width: 6),
                _ToggleChip(
                  keyName: 'filter-favorites',
                  label: 'Favorites',
                  selected: filter.favoritesOnly,
                  icon: filter.favoritesOnly
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  onSelected: (v) => controller.updateFilter(
                    filter.copyWith(favoritesOnly: v),
                  ),
                ),
              ],
              if (showReceivable) ...[
                const SizedBox(width: 6),
                _ToggleChip(
                  keyName: 'filter-receivable',
                  label: 'Receivable',
                  selected: filter.receivableOnly,
                  icon: Icons.sensors_rounded,
                  onSelected: (v) => controller.updateFilter(
                    filter.copyWith(
                      receivableOnly: v,
                      origin: controller.observer,
                    ),
                  ),
                ),
              ],
              if (showNationwide) ...[
                const SizedBox(width: 6),
                _ToggleChip(
                  keyName: 'filter-nationwide',
                  label: 'Nationwide',
                  selected: filter.includeNationwide,
                  icon: Icons.public_rounded,
                  onSelected: (v) => controller.updateFilter(
                    filter.copyWith(includeNationwide: v),
                  ),
                ),
              ],
            ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.keyName,
    required this.label,
    required this.selected,
    required this.icon,
    required this.onSelected,
  });

  final String keyName;
  final String label;
  final bool selected;
  final IconData icon;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      key: ValueKey(keyName),
      avatar: Icon(
        icon,
        size: 16,
        color: selected ? AppTheme.teal : AppTheme.textSecondary,
      ),
      label: Text(label),
      selected: selected,
      onSelected: onSelected,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _ServiceDropdown extends StatelessWidget {
  const _ServiceDropdown({required this.filter, required this.controller});
  final FrequencyQuery filter;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return _FilterMenuButton<String>(
      keyName: 'filter-service',
      label: filter.serviceType ?? 'Service',
      active: filter.serviceType != null,
      icon: Icons.category_outlined,
      items: [
        const PopupMenuItem(value: '', child: Text('All services')),
        for (final s in AtlasFilterBar.services)
          PopupMenuItem(value: s, child: Text(s)),
      ],
      onSelected: (value) => controller.updateFilter(
        filter.copyWith(
          serviceType: value.isEmpty ? null : value,
          clearService: value.isEmpty,
        ),
      ),
    );
  }
}

class _RepeaterDropdown extends StatelessWidget {
  const _RepeaterDropdown({required this.filter, required this.controller});
  final FrequencyQuery filter;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final current = filter.repeaterFilter;
    return _FilterMenuButton<RepeaterFilter>(
      keyName: 'filter-repeaters-menu',
      label: current == RepeaterFilter.all ? 'Repeaters' : current.label,
      active: current != RepeaterFilter.all,
      icon: Icons.cell_tower_rounded,
      items: [
        for (final option in RepeaterFilter.values)
          CheckedPopupMenuItem(
            value: option,
            checked: option == current,
            child: Text(option.label),
          ),
      ],
      onSelected: (value) =>
          controller.updateFilter(filter.withRepeaterFilter(value)),
    );
  }
}

class _HardwareDropdown extends StatelessWidget {
  const _HardwareDropdown({required this.filter, required this.controller});
  final FrequencyQuery filter;
  final AppController controller;

  static const clearValue = '__clear_hardware__';

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<Object>(
      key: const ValueKey('filter-hardware'),
      tooltip: filter.hardwareProfile?.label ?? 'Hardware',
      onSelected: (value) {
        if (value == clearValue) {
          controller.updateFilter(filter.copyWith(clearHardwareProfile: true));
        } else if (value is HardwareProfile) {
          controller.updateFilter(filter.copyWith(hardwareProfile: value));
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem<Object>(
          value: clearValue,
          child: Text('Any hardware'),
        ),
        for (final profile in HardwareProfile.values)
          PopupMenuItem<Object>(value: profile, child: Text(profile.label)),
      ],
      child: _FilterChipShell(
        label: filter.hardwareProfile?.label ?? 'Hardware',
        active: filter.hardwareProfile != null,
        icon: Icons.radio_rounded,
        trailing: Icons.arrow_drop_down_rounded,
      ),
    );
  }
}

class _SignalModeDropdown extends StatelessWidget {
  const _SignalModeDropdown({required this.filter, required this.controller});
  final FrequencyQuery filter;
  final AppController controller;

  static const clearValue = '__clear_signal__';

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<Object>(
      key: const ValueKey('filter-signal-mode'),
      tooltip: filter.signalMode?.label ?? 'Signal mode',
      onSelected: (value) {
        if (value == clearValue) {
          controller.updateFilter(filter.copyWith(clearSignalMode: true));
        } else if (value is SignalModeFilter) {
          controller.updateFilter(filter.copyWith(signalMode: value));
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem<Object>(
          value: clearValue,
          child: Text('Any mode'),
        ),
        for (final mode in SignalModeFilter.values)
          PopupMenuItem<Object>(value: mode, child: Text(mode.label)),
      ],
      child: _FilterChipShell(
        label: filter.signalMode?.label ?? 'Signal mode',
        active: filter.signalMode != null,
        icon: Icons.graphic_eq_rounded,
        trailing: Icons.arrow_drop_down_rounded,
      ),
    );
  }
}

class _FrequencyRangeButton extends StatelessWidget {
  const _FrequencyRangeButton({
    required this.filter,
    required this.controller,
  });
  final FrequencyQuery filter;
  final AppController controller;

  String get _label {
    if (filter.band != null && filter.band!.isNotEmpty) return filter.band!;
    if (filter.minHz != null || filter.maxHz != null) {
      final lo = filter.minHz == null
          ? '…'
          : (filter.minHz! / 1e6).toStringAsFixed(0);
      final hi = filter.maxHz == null
          ? '…'
          : (filter.maxHz! / 1e6).toStringAsFixed(0);
      return '$lo–$hi MHz';
    }
    return 'Frequency';
  }

  @override
  Widget build(BuildContext context) {
    return _FilterActionButton(
      keyName: 'filter-frequency-range',
      label: _label,
      active: filter.hasFrequencyRange,
      icon: Icons.straighten_rounded,
      onPressed: () => _openSheet(context),
    );
  }

  Future<void> _openSheet(BuildContext context) async {
    final minCtrl = TextEditingController(
      text: filter.minHz == null ? '' : (filter.minHz! / 1e6).toStringAsFixed(3),
    );
    final maxCtrl = TextEditingController(
      text: filter.maxHz == null ? '' : (filter.maxHz! / 1e6).toStringAsFixed(3),
    );
    FrequencyBandPreset? picked;
    for (final b in FrequencyBandPreset.values) {
      if (filter.minHz == b.minHz && filter.maxHz == b.maxHz) {
        picked = b;
        break;
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      builder: (sheet) {
        return StatefulBuilder(
          builder: (context, setLocal) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                20 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        gradient: AppTheme.accentGradient,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Frequency range',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final band in FrequencyBandPreset.values)
                        ChoiceChip(
                          key: ValueKey('band-${band.name}'),
                          label: Text('${band.label} · ${band.rangeLabel}'),
                          selected: picked == band,
                          onSelected: (_) {
                            setLocal(() {
                              picked = band;
                              minCtrl.text = band.minMhz.toStringAsFixed(0);
                              maxCtrl.text = band.maxMhz.toStringAsFixed(0);
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('filter-min-mhz'),
                          controller: minCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Min MHz',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setLocal(() => picked = null),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('filter-max-mhz'),
                          controller: maxCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Max MHz',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setLocal(() => picked = null),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () {
                          controller.updateFilter(
                            filter.copyWith(
                              clearMinHz: true,
                              clearMaxHz: true,
                              clearBand: true,
                            ),
                          );
                          Navigator.pop(sheet);
                        },
                        child: const Text('Clear'),
                      ),
                      const Spacer(),
                      FilledButton(
                        key: const ValueKey('filter-freq-apply'),
                        onPressed: () {
                          final minMhz = double.tryParse(minCtrl.text.trim());
                          final maxMhz = double.tryParse(maxCtrl.text.trim());
                          controller.updateFilter(
                            filter.copyWith(
                              minHz: minMhz == null ? null : minMhz * 1e6,
                              maxHz: maxMhz == null ? null : maxMhz * 1e6,
                              clearMinHz: minMhz == null,
                              clearMaxHz: maxMhz == null,
                              clearBand: true,
                            ),
                          );
                          Navigator.pop(sheet);
                        },
                        child: const Text('Apply'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _FilterMenuButton<T> extends StatelessWidget {
  const _FilterMenuButton({
    required this.keyName,
    required this.label,
    required this.active,
    required this.icon,
    required this.items,
    required this.onSelected,
  });

  final String keyName;
  final String label;
  final bool active;
  final IconData icon;
  final List<PopupMenuEntry<T>> items;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<T>(
      key: ValueKey(keyName),
      tooltip: label,
      onSelected: onSelected,
      itemBuilder: (_) => items,
      child: _FilterChipShell(
        label: label,
        active: active,
        icon: icon,
        trailing: Icons.arrow_drop_down_rounded,
      ),
    );
  }
}

class _FilterActionButton extends StatelessWidget {
  const _FilterActionButton({
    required this.keyName,
    required this.label,
    required this.active,
    required this.icon,
    required this.onPressed,
  });

  final String keyName;
  final String label;
  final bool active;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: ValueKey(keyName),
      onTap: onPressed,
      borderRadius: BorderRadius.circular(99),
      child: _FilterChipShell(
        label: label,
        active: active,
        icon: icon,
        trailing: Icons.unfold_more_rounded,
      ),
    );
  }
}

class _FilterChipShell extends StatelessWidget {
  const _FilterChipShell({
    required this.label,
    required this.active,
    required this.icon,
    required this.trailing,
  });

  final String label;
  final bool active;
  final IconData icon;
  final IconData trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
      decoration: BoxDecoration(
        color: active
            ? AppTheme.teal.withValues(alpha: 0.14)
            : AppTheme.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: active ? AppTheme.teal.withValues(alpha: 0.55) : AppTheme.hairline,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: active ? AppTheme.teal : AppTheme.textSecondary),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? AppTheme.textPrimary : AppTheme.textSecondary,
              ),
            ),
          ),
          Icon(trailing, size: 18, color: AppTheme.textSecondary),
        ],
      ),
    );
  }
}
