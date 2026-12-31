import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_controller.dart';
import '../core/rf/receiver_profile.dart';
import '../core/theme/app_theme.dart';
import '../data/models/query_filter.dart';
import 'region_selection_sheet.dart';

/// One compact bar shared by Explore and Map: a single **Filters** button with
/// an active-filter count badge, a short summary, and an optional quick Reset.
/// Nothing scrolls sideways. Every control lives in [FiltersSheet], which the
/// button opens. Filter state stays in [AppController], so Explore and Map
/// always show the same filters.
class AtlasFilterBar extends StatelessWidget {
  const AtlasFilterBar({
    super.key,
    this.showFavorites = true,
    this.showReceivable = true,
    this.showNationwide = false,
    this.showMapControls = false,
    this.topSpacing = AppTheme.sectionGap,
    this.bottomSpacing = AppTheme.sectionGap,
  });

  final bool showFavorites;
  final bool showReceivable;
  final bool showNationwide;

  /// Adds the Map-only Receiver and Terrain section to the sheet.
  final bool showMapControls;

  /// Space above the bar.
  final double topSpacing;

  /// Space below the bar, or below the active-filter chips when shown.
  final double bottomSpacing;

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
    final chips = activeFilterChips(
      controller,
      showNationwide: showNationwide,
      showMapControls: showMapControls,
    );
    final count = chips.length;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.pageInset,
        topSpacing,
        AppTheme.pageInset,
        bottomSpacing,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            key: const ValueKey('atlas-filter-bar'),
            color: AppTheme.card,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              side: BorderSide(color: AppTheme.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: InkWell(
                    key: const ValueKey('filters-button'),
                    onTap: () => showFiltersSheet(
                      context,
                      showFavorites: showFavorites,
                      showReceivable: showReceivable,
                      showNationwide: showNationwide,
                      showMapControls: showMapControls,
                    ),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      alignment: Alignment.center,
                      padding: EdgeInsets.fromLTRB(
                        AppTheme.filterBarPaddingH,
                        AppTheme.filterBarPaddingV,
                        count > 0 ? 8 : AppTheme.filterBarPaddingH,
                        AppTheme.filterBarPaddingV,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 20,
                            color: AppTheme.teal,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _BarLabels(
                              label: Text(
                                'Filters',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                              summary: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Flexible(
                                    child: Text(
                                      _summary(controller, chips),
                                      key: const ValueKey('filters-summary'),
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.end,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.expand_more_rounded,
                                    size: 20,
                                    color: AppTheme.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (count > 0) ...[
                            const SizedBox(width: 8),
                            Container(
                              key: const ValueKey('filter-count-badge'),
                              constraints: const BoxConstraints(minWidth: 22),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                gradient: AppTheme.accentGradient,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                '$count',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.2,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.onAccent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (count > 0) ...[
                  Container(width: 1, height: 26, color: AppTheme.hairline),
                  TextButton(
                    key: const ValueKey('filter-reset'),
                    onPressed: () => resetAllFilters(
                      controller,
                      includeMapControls: showMapControls,
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.teal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppTheme.filterBarPaddingH,
                        vertical: AppTheme.filterBarPaddingV,
                      ),
                      minimumSize: const Size(0, 48),
                      alignment: Alignment.center,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: const RoundedRectangleBorder(),
                    ),
                    child: const Text('Reset', maxLines: 1, softWrap: false),
                  ),
                ],
              ],
            ),
          ),
          if (chips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppTheme.sectionGap),
              child: _LimitedChips(
                key: const ValueKey('active-filter-chips'),
                chips: [for (final chip in chips) _ActiveChip(chip: chip)],
                more: [
                  for (var hidden = 1; hidden <= chips.length; hidden++)
                    _ActiveChip(
                      chip: ActiveFilterChip(
                        'chip-more-$hidden',
                        '+$hidden more',
                        () => showFiltersSheet(
                          context,
                          showFavorites: showFavorites,
                          showReceivable: showReceivable,
                          showNationwide: showNationwide,
                          showMapControls: showMapControls,
                        ),
                      ),
                      opensSheet: true,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Short bar summary such as "PA, NJ · 2 services".
  String _summary(AppController controller, List<ActiveFilterChip> chips) {
    if (chips.isEmpty) return 'All states · all channels';
    final f = controller.filter;
    final parts = <String>[];
    final states = controller.selectedStates;
    final counties = controller.selectedCounties;
    if (counties.isNotEmpty) {
      parts.add(
        counties.length <= 2
            ? counties.map((c) => '${c.name}, ${c.stateCode}').join(', ')
            : '${counties.length} counties',
      );
    }
    if (states.isNotEmpty) {
      final covered = counties.map((c) => c.stateCode).toSet();
      final open = states.where((s) => !covered.contains(s.code)).toList();
      if (open.isNotEmpty) {
        parts.add(
          open.length <= 3
              ? open.map((s) => s.code).join(', ')
              : '${open.length} states',
        );
      }
    }
    String group(int n, String one, String many) =>
        n == 1 ? '1 $one' : '$n $many';
    if (f.services.isNotEmpty) {
      parts.add(
        f.services.length == 1
            ? f.services.first
            : group(f.services.length, 'service', 'services'),
      );
    }
    if (f.repeatersOnly) parts.add(f.repeaterFilter.label);
    if (f.hasCustomRange) {
      parts.add(frequencyRangeLabel(f));
    } else if (f.selectedBands.isNotEmpty) {
      parts.add(f.selectedBands.map(bandLabel).join(', '));
    }
    if (f.hardware.isNotEmpty) {
      parts.add(
        f.hardware.length == 1
            ? f.hardware.first.label
            : group(f.hardware.length, 'hardware profile', 'hardware profiles'),
      );
    }
    if (f.signals.isNotEmpty) {
      parts.add(
        f.signals.length == 1
            ? f.signals.first.label
            : group(f.signals.length, 'mode', 'modes'),
      );
    }
    if (f.favoritesOnly) parts.add('Favorites');
    if (f.receivableOnly) parts.add('Receivable');
    if (parts.isEmpty) return chips.map((c) => c.label).join(' · ');
    return parts.join(' · ');
  }
}

/// Lays out the "Filters" label at its natural width on the left and gives all
/// remaining width to the right-aligned summary. Splitting a Row between a
/// Flexible label and an Expanded summary left unused space at the end.
class _BarLabels extends MultiChildRenderObjectWidget {
  _BarLabels({required Widget label, required Widget summary})
    : super(children: <Widget>[label, summary]);

  @override
  _RenderBarLabels createRenderObject(BuildContext context) =>
      _RenderBarLabels();
}

class _BarLabelsParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderBarLabels extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _BarLabelsParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _BarLabelsParentData> {
  static const double _gap = 12;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _BarLabelsParentData) {
      child.parentData = _BarLabelsParentData();
    }
  }

  @override
  void performLayout() {
    final label = firstChild!;
    final summary = lastChild!;
    final width = constraints.maxWidth;
    final gap = math.min(_gap, width);
    final available = math.max(0.0, width - gap);

    final naturalLabel = label.getMaxIntrinsicWidth(double.infinity);
    final naturalSummary = summary.getMaxIntrinsicWidth(double.infinity);
    // Keep room for part of the summary when space is tight.
    final reserved = math.min(naturalSummary, available * .4);
    final labelLimit = math.min(
      available,
      math.min(naturalLabel, available - reserved),
    );
    label.layout(
      BoxConstraints(maxWidth: math.max(0.0, labelLimit)),
      parentUsesSize: true,
    );
    final remaining = math.max(0.0, width - label.size.width - gap);
    summary.layout(
      BoxConstraints.tightFor(width: remaining),
      parentUsesSize: true,
    );
    size = constraints.constrain(
      Size(width, math.max(label.size.height, summary.size.height)),
    );
    (label.parentData! as _BarLabelsParentData).offset = Offset(
      0,
      (size.height - label.size.height) / 2,
    );
    (summary.parentData! as _BarLabelsParentData).offset = Offset(
      label.size.width + gap,
      (size.height - summary.size.height) / 2,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }
}

/// Opens the Filters bottom sheet (draggable, vertically scrollable).
Future<void> showFiltersSheet(
  BuildContext context, {
  bool showFavorites = true,
  bool showReceivable = true,
  bool showNationwide = false,
  bool showMapControls = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheet) => Padding(
      // Keep the MHz inputs above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.86,
        minChildSize: 0.45,
        maxChildSize: 0.96,
        builder: (_, scrollController) => FiltersSheet(
          scrollController: scrollController,
          showFavorites: showFavorites,
          showReceivable: showReceivable,
          showNationwide: showNationwide,
          showMapControls: showMapControls,
        ),
      ),
    ),
  );
}

/// Clears every filter shown in the sheet (including State/County), keeping
/// the search text. On Map it also restores the default Receiver and Terrain.
void resetAllFilters(
  AppController controller, {
  bool includeMapControls = false,
}) {
  controller.updateFilter(
    controller.filter.resetFilters().copyWith(
      clearState: true,
      clearCounty: true,
      includeNationwide: true,
    ),
  );
  // Saved filters are rewritten by the debounced save that follows.
  if (includeMapControls) {
    controller.setReceiver(ReceiverProfile.handheld);
    controller.setTerrain(TerrainPreset.suburban);
  }
}

class ActiveFilterChip {
  const ActiveFilterChip(this.keyName, this.label, this.onRemove);
  final String keyName;
  final String label;
  final VoidCallback onRemove;
}

String _mhz(double hz) {
  final mhz = hz / 1e6;
  var text = mhz.toStringAsFixed(3);
  while (text.contains('.') && text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  return text;
}

String bandLabel(String name) =>
    FrequencyBandPreset.values
        .where((b) => b.name == name || b.label == name)
        .firstOrNull
        ?.label ??
    name;

String frequencyRangeLabel(FrequencyQuery filter) {
  if (filter.hasCustomRange) {
    final lo = filter.minHz == null ? '…' : _mhz(filter.minHz!);
    final hi = filter.maxHz == null ? '…' : _mhz(filter.maxHz!);
    return '$lo–$hi MHz';
  }
  if (filter.selectedBands.isNotEmpty) {
    return filter.selectedBands.map(bandLabel).join(', ');
  }
  if (filter.band != null && filter.band!.isNotEmpty) return filter.band!;
  return 'Any frequency';
}

/// Active filters as removable chips; the list length is the badge count.
///
/// Badge rule: one per selected value in each multi-select group (State,
/// County, Service, Hardware profile, Signal mode, and each quick band), plus
/// one for a custom frequency range and one for each single on/off filter
/// (Repeaters & PL tones, Favorites, Receivable, nationwide off, and on Map a
/// non-default Receiver or Terrain).
List<ActiveFilterChip> activeFilterChips(
  AppController controller, {
  bool showNationwide = false,
  bool showMapControls = false,
}) {
  final f = controller.filter;
  final chips = <ActiveFilterChip>[];
  final states = controller.selectedStates;
  final counties = controller.selectedCounties;
  for (final state in states) {
    chips.add(
      ActiveFilterChip(
        states.length == 1 ? 'chip-state' : 'chip-state-${state.code}',
        state.code,
        () => controller.toggleState(state.code),
      ),
    );
  }
  for (final county in counties) {
    chips.add(
      ActiveFilterChip(
        counties.length == 1
            ? 'chip-county'
            : 'chip-county-${county.countyFips}',
        '${county.name}, ${county.stateCode}',
        () => controller.toggleCounty(county.countyFips),
      ),
    );
  }
  final services = f.services;
  for (final service in services) {
    chips.add(
      ActiveFilterChip(
        services.length == 1 ? 'chip-service' : 'chip-service-$service',
        service,
        () => controller.updateFilter(
          controller.filter.copyWith(
            serviceTypes: services.where((s) => s != service).toList(),
            clearService: services.length == 1,
          ),
        ),
      ),
    );
  }
  if (f.repeatersOnly) {
    chips.add(
      ActiveFilterChip('chip-repeaters', f.repeaterFilter.label, () {
        controller.updateFilter(
          controller.filter.withRepeaterFilter(RepeaterFilter.all),
        );
      }),
    );
  }
  if (f.hasCustomRange) {
    chips.add(
      ActiveFilterChip('chip-frequency', frequencyRangeLabel(f), () {
        controller.updateFilter(
          controller.filter.copyWith(clearMinHz: true, clearMaxHz: true),
        );
      }),
    );
  } else {
    final bands = f.selectedBands;
    for (final band in bands) {
      chips.add(
        ActiveFilterChip(
          bands.length == 1 ? 'chip-frequency' : 'chip-band-$band',
          bandLabel(band),
          () {
            final next = bands.where((b) => b != band).toList();
            controller.updateFilter(
              controller.filter.copyWith(bands: next, clearBand: next.isEmpty),
            );
          },
        ),
      );
    }
  }
  final hardware = f.hardware;
  for (final profile in hardware) {
    chips.add(
      ActiveFilterChip(
        hardware.length == 1
            ? 'chip-hardware'
            : 'chip-hardware-${profile.name}',
        profile.label,
        () {
          final next = hardware.where((h) => h != profile).toList();
          controller.updateFilter(
            controller.filter.copyWith(
              hardwareProfiles: next,
              clearHardwareProfile: next.isEmpty,
            ),
          );
        },
      ),
    );
  }
  final signals = f.signals;
  for (final mode in signals) {
    chips.add(
      ActiveFilterChip(
        signals.length == 1 ? 'chip-signal' : 'chip-signal-${mode.name}',
        mode.label,
        () {
          final next = signals.where((m) => m != mode).toList();
          controller.updateFilter(
            controller.filter.copyWith(
              signalModes: next,
              clearSignalMode: next.isEmpty,
            ),
          );
        },
      ),
    );
  }
  if (f.favoritesOnly) {
    chips.add(
      ActiveFilterChip('chip-favorites', 'Favorites', () {
        controller.updateFilter(
          controller.filter.copyWith(favoritesOnly: false),
        );
      }),
    );
  }
  if (f.receivableOnly) {
    chips.add(
      ActiveFilterChip('chip-receivable', 'Receivable', () {
        controller.updateFilter(
          controller.filter.copyWith(receivableOnly: false),
        );
      }),
    );
  }
  if (showNationwide && !f.includeNationwide) {
    chips.add(
      ActiveFilterChip('chip-nationwide', 'No nationwide channels', () {
        controller.updateFilter(
          controller.filter.copyWith(includeNationwide: true),
        );
      }),
    );
  }
  if (showMapControls) {
    if (controller.receiver.kind != ReceiverProfile.handheld.kind) {
      chips.add(
        ActiveFilterChip('chip-receiver', controller.receiver.label, () {
          controller.setReceiver(ReceiverProfile.handheld);
        }),
      );
    }
    if (controller.terrain != TerrainPreset.suburban) {
      chips.add(
        ActiveFilterChip('chip-terrain', controller.terrain.label, () {
          controller.setTerrain(TerrainPreset.suburban);
        }),
      );
    }
  }
  return chips;
}

/// Shows active-filter chips in at most two rows. If they don't fit, the last
/// visible chip is "+N more", which opens the Filters sheet.
class _LimitedChips extends MultiChildRenderObjectWidget {
  _LimitedChips({
    super.key,
    required List<Widget> chips,
    required List<Widget> more,
  }) : chipCount = chips.length,
       super(children: <Widget>[...chips, ...more]);

  final int chipCount;

  @override
  _RenderLimitedChips createRenderObject(BuildContext context) =>
      _RenderLimitedChips(chipCount);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLimitedChips renderObject,
  ) {
    renderObject.chipCount = chipCount;
  }
}

class _LimitedChipsData extends ContainerBoxParentData<RenderBox> {}

class _RenderLimitedChips extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _LimitedChipsData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _LimitedChipsData> {
  _RenderLimitedChips(this._chipCount);

  static const double _spacing = 6;
  static const double _runSpacing = 6;

  int _chipCount;
  set chipCount(int value) {
    if (_chipCount == value) return;
    _chipCount = value;
    markNeedsLayout();
  }

  List<RenderBox> _visible = [];

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _LimitedChipsData) {
      child.parentData = _LimitedChipsData();
    }
  }

  @override
  void performLayout() {
    final children = getChildrenAsList();
    final width = constraints.maxWidth;
    for (final child in children) {
      child.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
    }
    final count = math.min(_chipCount, children.length);

    (List<Offset>, double)? arrange(List<RenderBox> items) {
      final offsets = <Offset>[];
      var x = 0.0;
      var y = 0.0;
      var row = 0;
      var rowHeight = 0.0;
      for (final item in items) {
        if (x > 0 && x + item.size.width > width + 0.01) {
          row++;
          if (row >= 2) return null;
          x = 0;
          y += rowHeight + _runSpacing;
          rowHeight = 0;
        }
        offsets.add(Offset(x, y));
        x += item.size.width + _spacing;
        rowHeight = math.max(rowHeight, item.size.height);
      }
      return (offsets, y + rowHeight);
    }

    var chosen = children.take(count).toList();
    var layout = arrange(chosen);
    if (layout == null) {
      for (var shown = count - 1; shown >= 0; shown--) {
        final hidden = count - shown;
        final moreIndex = count + hidden - 1;
        chosen = [
          ...children.take(shown),
          if (moreIndex < children.length) children[moreIndex],
        ];
        layout = arrange(chosen);
        if (layout != null) break;
      }
    }

    _visible = layout == null ? <RenderBox>[] : chosen;
    var height = 0.0;
    if (layout != null) {
      for (var i = 0; i < _visible.length; i++) {
        (_visible[i].parentData! as _LimitedChipsData).offset = layout.$1[i];
      }
      height = layout.$2;
    }
    size = constraints.constrain(Size(width.isFinite ? width : 0, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in _visible) {
      final data = child.parentData! as _LimitedChipsData;
      context.paintChild(child, offset + data.offset);
    }
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final data = child.parentData! as _LimitedChipsData;
    transform.multiply(
      Matrix4.translationValues(data.offset.dx, data.offset.dy, 0),
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in _visible.reversed) {
      final data = child.parentData! as _LimitedChipsData;
      final hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (BoxHitTestResult result, Offset transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    _visible.forEach(visitor);
  }
}

class _ActiveChip extends StatelessWidget {
  const _ActiveChip({required this.chip, this.opensSheet = false});
  final ActiveFilterChip chip;
  final bool opensSheet;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.teal.withValues(alpha: 0.14),
      shape: StadiumBorder(
        side: BorderSide(color: AppTheme.teal.withValues(alpha: 0.55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey(chip.keyName),
        onTap: chip.onRemove,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 5, 7, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  chip.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              if (!opensSheet) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.close_rounded,
                  size: 15,
                  color: AppTheme.textPrimary,
                  semanticLabel: 'Remove',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The Filters panel: every filter stacked full-width, with live updates,
/// **Reset all** and **Done**.
class FiltersSheet extends StatefulWidget {
  const FiltersSheet({
    super.key,
    required this.scrollController,
    this.showFavorites = true,
    this.showReceivable = true,
    this.showNationwide = false,
    this.showMapControls = false,
  });

  final ScrollController scrollController;
  final bool showFavorites;
  final bool showReceivable;
  final bool showNationwide;
  final bool showMapControls;

  @override
  State<FiltersSheet> createState() => _FiltersSheetState();
}

class _FiltersSheetState extends State<FiltersSheet> {
  late final TextEditingController _min;
  late final TextEditingController _max;
  String? _rangeError;

  static final RegExp _mhzPattern = RegExp(
    r'^(?:[0-9]+(?:[.,][0-9]*)?|[.,][0-9]+)$',
  );

  static double? _parseMhz(String text) {
    if (!_mhzPattern.hasMatch(text)) return null;
    final value = double.tryParse(text.replaceAll(',', '.'));
    if (value == null || !value.isFinite || value < 0) return null;
    final hz = value * 1e6;
    return hz.isFinite ? hz : null;
  }

  void _setRangeError(String? error) {
    if (_rangeError != error) {
      setState(() => _rangeError = error);
    }
  }

  @override
  void initState() {
    super.initState();
    final f = context.read<AppController>().filter;
    _min = TextEditingController(text: f.minHz == null ? '' : _mhz(f.minHz!));
    _max = TextEditingController(text: f.maxHz == null ? '' : _mhz(f.maxHz!));
  }

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _applyTypedRange(AppController controller) {
    final f = controller.filter;
    final minText = _min.text.trim();
    final maxText = _max.text.trim();
    final minHz = minText.isEmpty ? null : _parseMhz(minText);
    final maxHz = maxText.isEmpty ? null : _parseMhz(maxText);
    // Keep the last valid range while an entry is invalid or half-typed.
    if ((minText.isNotEmpty && minHz == null) ||
        (maxText.isNotEmpty && maxHz == null)) {
      _setRangeError('Enter frequencies as numbers of 0 MHz or more.');
      return;
    }
    var low = minHz;
    var high = maxHz;
    if (low != null && high != null && low > high) {
      // Keep the filter valid immediately; reorder the fields when editing ends.
      low = maxHz;
      high = minHz;
    }
    _setRangeError(null);
    if (low == f.minHz && high == f.maxHz) return;
    controller.updateFilter(
      f.copyWith(
        minHz: low,
        maxHz: high,
        clearMinHz: low == null,
        clearMaxHz: high == null,
        clearBand: true,
      ),
    );
  }

  void _normalizeRangeFields(AppController controller) {
    _applyTypedRange(controller);
    if (_rangeError != null) return;
    final minHz = _parseMhz(_min.text.trim());
    final maxHz = _parseMhz(_max.text.trim());
    if (minHz != null && maxHz != null && minHz > maxHz) {
      final previousMin = _min.text;
      _min.text = _max.text;
      _max.text = previousMin;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final f = controller.filter;
    final states = controller.selectedStates;
    final counties = controller.selectedCounties;
    final chips = activeFilterChips(
      controller,
      showNationwide: widget.showNationwide,
      showMapControls: widget.showMapControls,
    );

    return Material(
      key: const ValueKey('filters-sheet'),
      color: AppTheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              gradient: AppTheme.accentGradient,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 8, 4),
            child: Row(
              children: [
                Icon(Icons.tune_rounded, color: AppTheme.teal),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    chips.isEmpty
                        ? 'Filters'
                        : 'Filters · ${chips.length} active',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  key: const ValueKey('filters-close'),
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppTheme.hairline),
          Expanded(
            child: ListView(
              key: const ValueKey('filters-sheet-list'),
              controller: widget.scrollController,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: [
                const _SectionLabel('Location'),
                _PickerRow(
                  keyName: 'filter-state',
                  icon: Icons.flag_outlined,
                  label: 'State',
                  value: _statesLabel(controller),
                  active: states.isNotEmpty,
                  onTap: () => pickStateRegion(context, controller),
                ),
                const SizedBox(height: 8),
                _PickerRow(
                  keyName: 'filter-county',
                  icon: Icons.location_city_outlined,
                  label: 'County',
                  value: _countiesLabel(controller),
                  active: counties.isNotEmpty,
                  onTap: () => pickCountyRegion(context, controller),
                ),
                const SizedBox(height: 22),
                const _SectionLabel('Channels'),
                _MultiChoiceGroup(
                  keyName: 'filter-service',
                  label: 'Service',
                  options: [
                    for (final service in AtlasFilterBar.services)
                      (id: service, label: service),
                  ],
                  selected: f.services.toSet(),
                  onChanged: (next) => controller.updateFilter(
                    controller.filter.copyWith(
                      serviceTypes: [
                        for (final service in AtlasFilterBar.services)
                          if (next.contains(service)) service,
                      ],
                      clearService: next.isEmpty,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _DropdownRow<RepeaterFilter>(
                  keyName: 'filter-repeaters-menu',
                  icon: Icons.cell_tower_rounded,
                  label: 'Repeaters & PL tones',
                  value: f.repeaterFilter,
                  items: [
                    for (final option in RepeaterFilter.values)
                      DropdownMenuItem(
                        value: option,
                        child: Text(option.label),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      controller.updateFilter(
                        controller.filter.withRepeaterFilter(value),
                      );
                    }
                  },
                ),
                const SizedBox(height: 22),
                const _SectionLabel('Frequency range'),
                _MultiChoiceGroup(
                  keyName: 'filter-bands',
                  label: 'Quick bands',
                  enabled: !f.hasCustomRange,
                  options: [
                    for (final band in FrequencyBandPreset.values)
                      (
                        id: band.name,
                        label: '${band.label} · ${band.rangeLabel}',
                      ),
                  ],
                  selected: f.hasCustomRange
                      ? <String>{}
                      : f.selectedBands.toSet(),
                  keyFor: (id) => 'band-$id',
                  onChanged: (next) => controller.updateFilter(
                    controller.filter.copyWith(
                      bands: [
                        for (final band in FrequencyBandPreset.values)
                          if (next.contains(band.name)) band.name,
                      ],
                      clearBand: next.isEmpty,
                    ),
                  ),
                ),
                if (f.hasCustomRange)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Custom min/max is set, so the quick bands are off. Clear the custom range to use bands.',
                      key: const ValueKey('bands-custom-note'),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('filter-min-mhz'),
                        controller: _min,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.next,
                        onSubmitted: (_) => _normalizeRangeFields(controller),
                        decoration: const InputDecoration(
                          labelText: 'Min MHz',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => _applyTypedRange(controller),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('filter-max-mhz'),
                        controller: _max,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _normalizeRangeFields(controller),
                        decoration: const InputDecoration(
                          labelText: 'Max MHz',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => _applyTypedRange(controller),
                      ),
                    ),
                  ],
                ),
                if (_rangeError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _rangeError!,
                      key: const ValueKey('filter-frequency-error'),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (f.hasFrequencyRange || _rangeError != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('filter-frequency-clear'),
                      onPressed: () {
                        _min.clear();
                        _setRangeError(null);
                        _max.clear();
                        controller.updateFilter(
                          controller.filter.copyWith(
                            clearMinHz: true,
                            clearMaxHz: true,
                            clearBand: true,
                          ),
                        );
                      },
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('Clear frequency range'),
                    ),
                  ),
                const SizedBox(height: 22),
                const _SectionLabel('Radio'),
                _MultiChoiceGroup(
                  keyName: 'filter-hardware',
                  label: 'Hardware profile',
                  options: [
                    for (final profile in HardwareProfile.values)
                      (id: profile.name, label: profile.label),
                  ],
                  selected: {for (final h in f.hardware) h.name},
                  onChanged: (next) => controller.updateFilter(
                    controller.filter.copyWith(
                      hardwareProfiles: [
                        for (final h in HardwareProfile.values)
                          if (next.contains(h.name)) h,
                      ],
                      clearHardwareProfile: next.isEmpty,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _MultiChoiceGroup(
                  keyName: 'filter-signal-mode',
                  label: 'Signal mode',
                  options: [
                    for (final mode in SignalModeFilter.values)
                      (id: mode.name, label: mode.label),
                  ],
                  selected: {for (final m in f.signals) m.name},
                  onChanged: (next) => controller.updateFilter(
                    controller.filter.copyWith(
                      signalModes: [
                        for (final m in SignalModeFilter.values)
                          if (next.contains(m.name)) m,
                      ],
                      clearSignalMode: next.isEmpty,
                    ),
                  ),
                ),
                if (widget.showFavorites ||
                    widget.showReceivable ||
                    widget.showNationwide) ...[
                  const SizedBox(height: 22),
                  const _SectionLabel('Show only'),
                  if (widget.showFavorites)
                    _SwitchRow(
                      keyName: 'filter-favorites',
                      icon: Icons.star_rounded,
                      label: 'Favorites',
                      value: f.favoritesOnly,
                      onChanged: (v) => controller.updateFilter(
                        controller.filter.copyWith(favoritesOnly: v),
                      ),
                    ),
                  if (widget.showReceivable)
                    _SwitchRow(
                      keyName: 'filter-receivable',
                      icon: Icons.sensors_rounded,
                      label: 'Receivable from my location',
                      value: f.receivableOnly,
                      onChanged: (v) => controller.updateFilter(
                        controller.filter.copyWith(
                          receivableOnly: v,
                          origin: controller.observer,
                        ),
                      ),
                    ),
                  if (widget.showNationwide)
                    _SwitchRow(
                      keyName: 'filter-nationwide',
                      icon: Icons.public_rounded,
                      label: 'Include nationwide channels',
                      value: f.includeNationwide,
                      onChanged: (v) => controller.updateFilter(
                        controller.filter.copyWith(includeNationwide: v),
                      ),
                    ),
                ],
                if (widget.showMapControls) ...[
                  const SizedBox(height: 22),
                  const _SectionLabel(
                    'Map range estimate',
                    keyName: 'map-receiver-terrain',
                  ),
                  _DropdownRow<ReceiverKind>(
                    keyName: 'map-receiver',
                    icon: Icons.settings_input_antenna_rounded,
                    label: 'Receiver',
                    value: controller.receiver.kind,
                    items: [
                      for (final profile in ReceiverProfile.all)
                        DropdownMenuItem(
                          value: profile.kind,
                          child: Text(
                            profile.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (kind) {
                      if (kind != null) {
                        controller.setReceiver(ReceiverProfile.byKind(kind));
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  _DropdownRow<TerrainPreset>(
                    keyName: 'map-terrain',
                    icon: Icons.terrain_rounded,
                    label: 'Terrain',
                    value: controller.terrain,
                    items: [
                      for (final terrain in TerrainPreset.values)
                        DropdownMenuItem(
                          value: terrain,
                          child: Text(terrain.label),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) controller.setTerrain(value);
                    },
                  ),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: AppTheme.hairline),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('filters-reset-all'),
                      onPressed: chips.isEmpty && f.includeNationwide
                          ? null
                          : () {
                              _min.clear();
                              _max.clear();
                              _setRangeError(null);
                              resetAllFilters(
                                controller,
                                includeMapControls: widget.showMapControls,
                              );
                            },
                      icon: const Icon(Icons.restart_alt_rounded, size: 18),
                      label: const Text('Reset all'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('filters-done'),
                      onPressed: () {
                        _normalizeRangeFields(controller);
                        if (_rangeError != null) {
                          return;
                        }
                        Navigator.pop(context);
                      },
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 46),
                      ),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _statesLabel(AppController controller) {
  final states = controller.selectedStates;
  if (states.isEmpty) return 'All states';
  if (states.length <= 3) return states.map((s) => s.name).join(', ');
  return '${states.length} states';
}

String _countiesLabel(AppController controller) {
  final counties = controller.selectedCounties;
  if (counties.isEmpty) return 'All counties';
  if (counties.length <= 2) {
    return counties.map((c) => '${c.name}, ${c.stateCode}').join(', ');
  }
  return '${counties.length} counties';
}

/// Toggle chips for one multi-select group, with Select all and Clear.
class _MultiChoiceGroup extends StatelessWidget {
  const _MultiChoiceGroup({
    required this.keyName,
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
    this.keyFor,
  });

  final String keyName;
  final String label;
  final List<({String id, String label})> options;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final bool enabled;
  final String Function(String id)? keyFor;

  @override
  Widget build(BuildContext context) {
    final all = selected.length >= options.length;
    return Column(
      key: ValueKey(keyName),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              selected.isEmpty ? label : '$label · ${selected.length}',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: enabled ? null : AppTheme.textSecondary,
              ),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  key: ValueKey('$keyName-select-all'),
                  onPressed: !enabled || all
                      ? null
                      : () => onChanged({for (final o in options) o.id}),
                  child: const Text('Select all'),
                ),
                TextButton(
                  key: ValueKey('$keyName-clear'),
                  onPressed: !enabled || selected.isEmpty
                      ? null
                      : () => onChanged(<String>{}),
                  child: const Text('Clear'),
                ),
              ],
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              FilterChip(
                key: ValueKey(
                  keyFor == null ? '$keyName-${option.id}' : keyFor!(option.id),
                ),
                label: Text(option.label),
                selected: selected.contains(option.id),
                onSelected: !enabled
                    ? null
                    : (_) {
                        final next = {...selected};
                        if (!next.remove(option.id)) next.add(option.id);
                        onChanged(next);
                      },
              ),
          ],
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {this.keyName});
  final String text;
  final String? keyName;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.titleMedium;
    return Padding(
      key: keyName == null ? null : ValueKey(keyName),
      padding: const EdgeInsets.only(left: 2, bottom: 10),
      child: Text(
        text.toUpperCase(),
        style: (base ?? const TextStyle()).copyWith(
          fontSize: 14.5,
          letterSpacing: 0.9,
          fontWeight: FontWeight.w800,
          color: AppTheme.textPrimary,
        ),
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.keyName,
    required this.icon,
    required this.label,
    required this.value,
    required this.active,
    required this.onTap,
  });

  final String keyName;
  final IconData icon;
  final String label;
  final String value;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _RowShell(
      active: active,
      child: InkWell(
        key: ValueKey(keyName),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: active ? AppTheme.teal : AppTheme.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _DropdownRow<T> extends StatelessWidget {
  const _DropdownRow({
    required this.keyName,
    required this.icon,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String keyName;
  final IconData icon;
  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final active = value is String ? (value as String).isNotEmpty : _nonDefault;
    return _RowShell(
      active: active,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 10, 2),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: active ? AppTheme.teal : AppTheme.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<T>(
                      key: ValueKey(keyName),
                      value: value,
                      isExpanded: true,
                      borderRadius: BorderRadius.circular(14),
                      dropdownColor: AppTheme.cardHigh,
                      icon: Icon(
                        Icons.expand_more_rounded,
                        color: AppTheme.textSecondary,
                      ),
                      items: items,
                      onChanged: onChanged,
                      selectedItemBuilder: (context) => [
                        for (final item in items)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: DefaultTextStyle.merge(
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: active
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: AppTheme.textPrimary,
                              ),
                              child: item.child,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool get _nonDefault {
    if (value is RepeaterFilter) return value != RepeaterFilter.all;
    if (value is ReceiverKind) return value != ReceiverProfile.handheld.kind;
    if (value is TerrainPreset) return value != TerrainPreset.suburban;
    return true;
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.keyName,
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String keyName;
  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final active = keyName == 'filter-nationwide' ? !value : value;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _RowShell(
        active: active,
        child: SwitchListTile(
          key: ValueKey(keyName),
          value: value,
          onChanged: onChanged,
          dense: true,
          secondary: Icon(icon, color: AppTheme.textSecondary),
          title: Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: AppTheme.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _RowShell extends StatelessWidget {
  const _RowShell({required this.child, required this.active});
  final Widget child;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppTheme.teal.withValues(alpha: 0.10) : AppTheme.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: active
              ? AppTheme.teal.withValues(alpha: 0.55)
              : AppTheme.hairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: child,
      ),
    );
  }
}
