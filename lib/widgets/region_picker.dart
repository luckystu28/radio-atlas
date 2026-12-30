import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_controller.dart';
import '../core/formatters.dart';
import '../core/theme/app_theme.dart';
import '../data/models/pack_info.dart';

/// State and county buttons shared by Explore and Map.
class RegionPicker extends StatelessWidget {
  const RegionPicker({super.key, this.onChanged});

  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final state = controller.selectedState;
    final county = controller.selectedCounty;
    return Row(
      children: [
        Expanded(
          child: _PickButton(
            icon: Icons.flag_outlined,
            label: state?.name ?? 'All states',
            active: state != null,
            onTap: () async {
              if (await pickStateRegion(context, controller)) onChanged?.call();
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _PickButton(
            icon: Icons.location_city_outlined,
            label: county?.name ?? 'All counties',
            active: county != null,
            onTap: () async {
              if (await pickCountyRegion(context, controller)) {
                onChanged?.call();
              }
            },
          ),
        ),
      ],
    );
  }
}

/// Returns the chosen id, an empty string for "all", or null if dismissed.
Future<String?> _pick(
  BuildContext context, {
  required String title,
  required String allLabel,
  required List<({String id, String title, int count})> items,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    builder: (_) => _PickSheet(title: title, allLabel: allLabel, items: items),
  );
}

/// Opens the searchable state list and applies the choice (clearing the county).
Future<bool> pickStateRegion(
  BuildContext context,
  AppController controller,
) async {
  final picked = await _pick(
    context,
    title: 'State',
    allLabel: 'All states',
    items: [
      for (final s in controller.services.states)
        (id: s.code, title: s.name, count: s.recordCount),
    ],
  );
  if (picked == null) return false;
  controller.setRegion(stateCode: picked.isEmpty ? null : picked);
  return true;
}

/// Opens the searchable county list (scoped to the chosen state) and applies it.
Future<bool> pickCountyRegion(
  BuildContext context,
  AppController controller,
) async {
  final state = controller.selectedState;
  final List<CountyRef> counties = state == null
      ? controller.services.counties
      : controller.services.index.countiesByState[state.code]!;
  final picked = await _pick(
    context,
    title: 'County',
    allLabel: 'All counties',
    items: [
      for (final c in counties)
        (
          id: c.countyFips,
          title: state == null ? '${c.name}, ${c.stateCode}' : c.name,
          count: c.recordCount,
        ),
    ],
  );
  if (picked == null) return false;
  controller.setRegion(
    stateCode: picked.isEmpty ? state?.code : controller.stateOfCounty(picked),
    countyFips: picked.isEmpty ? null : picked,
  );
  return true;
}

class _PickButton extends StatelessWidget {
  const _PickButton({
    required this.label,
    required this.onTap,
    required this.icon,
    required this.active,
  });
  final String label;
  final VoidCallback onTap;
  final IconData icon;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return Material(
      color: active ? AppTheme.teal.withValues(alpha: 0.10) : AppTheme.card,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: active
                  ? AppTheme.teal.withValues(alpha: 0.55)
                  : AppTheme.hairline,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 17,
                color: active ? AppTheme.teal : AppTheme.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active
                        ? AppTheme.textPrimary
                        : AppTheme.textSecondary,
                  ),
                ),
              ),
              Icon(
                Icons.expand_more_rounded,
                size: 20,
                color: AppTheme.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickSheet extends StatefulWidget {
  const _PickSheet({
    required this.title,
    required this.allLabel,
    required this.items,
  });
  final String title;
  final String allLabel;
  final List<({String id, String title, int count})> items;

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? widget.items
        : widget.items
              .where((i) => matchesWords(i.title, q) || i.id.toLowerCase() == q)
              .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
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
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Choose ${widget.title.toLowerCase()}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  Text(
                    '${formatCount(widget.items.length)} ${widget.title.toLowerCase() == 'state' ? 'states' : 'counties'}',
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search ${widget.title.toLowerCase()}',
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: shown.isEmpty && q.isNotEmpty
                  ? Center(
                      child: Text(
                        'No ${widget.title.toLowerCase()} matches "$_query"',
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: shown.length + 1,
                      itemBuilder: (context, i) {
                        if (i == 0) {
                          return ListTile(
                            leading: Icon(
                              Icons.public_rounded,
                              color: AppTheme.teal,
                            ),
                            title: Text(
                              widget.allLabel,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onTap: () => Navigator.pop(context, ''),
                          );
                        }
                        final item = shown[i - 1];
                        return ListTile(
                          title: Text(item.title),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.hairline,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              formatCount(item.count),
                              style: AppTheme.mono(
                                size: 11.5,
                                weight: FontWeight.w500,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ),
                          onTap: () => Navigator.pop(context, item.id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
