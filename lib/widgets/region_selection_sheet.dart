import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/formatters.dart';
import '../core/theme/app_theme.dart';
import '../data/models/pack_info.dart';

/// One selectable row in a multi-select region sheet.
class RegionChoice {
  const RegionChoice({
    required this.id,
    required this.title,
    required this.count,
    this.group,
    this.subtitle,
  });
  final String id;
  final String title;
  final int count;

  /// Optional group heading, such as the state a county belongs to.
  final String? group;

  /// Optional secondary caption, e.g. 'Not downloaded'.
  final String? subtitle;
}

/// Searchable checkbox list with Select all, Clear and Done.
class MultiPickSheet extends StatefulWidget {
  const MultiPickSheet({
    super.key,
    required this.title,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.searchable = true,
  });

  final String title;
  final List<RegionChoice> items;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final bool searchable;

  @override
  State<MultiPickSheet> createState() => _MultiPickSheetState();
}

class _MultiPickSheetState extends State<MultiPickSheet> {
  String _query = '';
  late final Set<String> _selected = {...widget.selected};

  void _set(Set<String> next) {
    setState(() {
      _selected
        ..clear()
        ..addAll(next);
    });
    widget.onChanged({..._selected});
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? widget.items
        : widget.items
              .where(
                (i) =>
                    matchesWords(i.title, q) ||
                    i.id.toLowerCase() == q ||
                    (i.group?.toLowerCase().contains(q) ?? false),
              )
              .toList();
    final rows = <Widget>[];
    String? group;
    for (final item in shown) {
      if (item.group != null && item.group != group) {
        group = item.group;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Text(
              group!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
        );
      }
      final checked = _selected.contains(item.id);
      void toggle() {
        final next = {..._selected};
        if (!next.remove(item.id)) next.add(item.id);
        _set(next);
      }

      rows.add(
        ListTile(
          key: ValueKey('pick-${item.id}'),
          leading: Checkbox(value: checked, onChanged: (_) => toggle()),
          title: Text(item.title),
          subtitle: item.subtitle == null
              ? null
              : Text(
                  item.subtitle!,
                  style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
          trailing: Text(
            formatCount(item.count),
            style: AppTheme.mono(
              size: 11.5,
              weight: FontWeight.w500,
              color: AppTheme.textSecondary,
            ),
          ),
          selected: checked,
          onTap: toggle,
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    'Choose ${widget.title.toLowerCase()}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton(
                        key: const ValueKey('pick-select-all'),
                        onPressed: () =>
                            _set({..._selected, for (final i in shown) i.id}),
                        child: const Text('Select all'),
                      ),
                      TextButton(
                        key: const ValueKey('pick-clear'),
                        onPressed: _selected.isEmpty ? null : () => _set({}),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (widget.searchable)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  key: const ValueKey('pick-search'),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Search ${widget.title.toLowerCase()}',
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            Flexible(
              child: rows.isEmpty
                  ? Center(
                      child: Text(
                        'No ${widget.title.toLowerCase()} matches "$_query"',
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 16),
                      children: rows,
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('pick-done'),
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      _selected.isEmpty
                          ? 'Done'
                          : 'Done · ${_selected.length} selected',
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showMulti(BuildContext context, Widget sheet) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    builder: (_) => sheet,
  );
}

/// Opens the searchable multi-select state list.
Future<void> pickStateRegion(BuildContext context, AppController controller) {
  final loaded = controller.loadedStates;
  final states = [
    ...controller.services.states.where(
      (s) => loaded.isEmpty || loaded.contains(s.code),
    ),
    if (loaded.isNotEmpty)
      ...controller.services.states.where((s) => !loaded.contains(s.code)),
  ];
  return _showMulti(
    context,
    MultiPickSheet(
      title: 'States',
      selected: controller.filter.states.toSet(),
      items: [
        for (final s in states)
          RegionChoice(
            id: s.code,
            title: s.name,
            count: s.recordCount,
            subtitle: loaded.isNotEmpty && !loaded.contains(s.code)
                ? 'Not downloaded'
                : null,
          ),
      ],
      // Clearing every state also clears its counties. Choosing a county
      // first (with no state) still goes through the county picker.
      onChanged: (next) => controller.setRegions(
        stateCodes: next,
        countyFips: next.isEmpty ? const [] : controller.filter.counties,
      ),
    ),
  );
}

/// Opens the searchable multi-select county list, grouped by selected state.
Future<void> pickCountyRegion(BuildContext context, AppController controller) {
  final states = controller.selectedStates;
  final counties = <CountyRef>[];
  if (states.isEmpty) {
    counties.addAll(controller.services.counties);
  } else {
    for (final state in states) {
      counties.addAll(
        controller.services.index.countiesByState[state.code] ?? const [],
      );
    }
  }
  final names = {for (final s in controller.services.states) s.code: s.name};
  return _showMulti(
    context,
    MultiPickSheet(
      title: 'Counties',
      selected: controller.filter.counties.toSet(),
      items: [
        for (final c in counties)
          RegionChoice(
            id: c.countyFips,
            title: c.name,
            count: c.recordCount,
            group: states.length == 1
                ? null
                : names[c.stateCode] ?? c.stateCode,
          ),
      ],
      onChanged: (next) => controller.setRegions(
        stateCodes: controller.filter.states,
        countyFips: next,
      ),
    ),
  );
}
