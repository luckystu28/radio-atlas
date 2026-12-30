import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_controller.dart';
import '../../core/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/frequency_tile.dart';
import '../../widgets/region_picker.dart';
import '../../widgets/ui_kit.dart';
import '../../widgets/wave_background.dart';
import '../detail/frequency_detail_sheet.dart';
import '../presets/presets_page.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();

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
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 240) {
        context.read<AppController>().loadMore();
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _submitSearch(AppController controller, String value) {
    controller.updateFilter(
      controller.filter.copyWith(
        text: value,
        clearText: value.trim().isEmpty,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final filter = controller.filter;
    return Scaffold(
      body: Column(
        children: [
          _ExploreHero(
            controller: controller,
            search: _search,
            onSubmit: (v) => _submitSearch(controller, v),
            onClear: () {
              _search.clear();
              _submitSearch(controller, '');
              setState(() {});
            },
            onChanged: () => setState(() {}),
          ),
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                FilterChip(
                  avatar: Icon(
                    filter.favoritesOnly ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 18,
                    color: filter.favoritesOnly ? AppTheme.amber : AppTheme.textSecondary,
                  ),
                  label: const Text('Favorites'),
                  selected: filter.favoritesOnly,
                  onSelected: (v) => controller.updateFilter(
                    filter.copyWith(favoritesOnly: v),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  key: const ValueKey('filter-repeaters'),
                  avatar: Icon(
                    Icons.cell_tower_rounded,
                    size: 18,
                    color: filter.repeatersOnly ? AppTheme.teal : AppTheme.textSecondary,
                  ),
                  label: const Text('Repeaters'),
                  selected: filter.repeatersOnly,
                  onSelected: (v) => controller.updateFilter(
                    filter.copyWith(repeatersOnly: v, toneOnly: v ? filter.toneOnly : false),
                  ),
                ),
                if (filter.repeatersOnly) ...[
                  const SizedBox(width: 8),
                  FilterChip(
                    key: const ValueKey('filter-has-tone'),
                    avatar: Icon(
                      Icons.graphic_eq_rounded,
                      size: 18,
                      color: filter.toneOnly ? AppTheme.teal : AppTheme.textSecondary,
                    ),
                    label: const Text('Has PL tone'),
                    selected: filter.toneOnly,
                    onSelected: (v) => controller.updateFilter(
                      filter.copyWith(toneOnly: v),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                FilterChip(
                  avatar: Icon(
                    Icons.sensors_rounded,
                    size: 18,
                    color: filter.receivableOnly ? AppTheme.teal : AppTheme.textSecondary,
                  ),
                  label: const Text('Receivable'),
                  selected: filter.receivableOnly,
                  onSelected: (v) => controller.updateFilter(
                    filter.copyWith(receivableOnly: v, origin: controller.observer),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  avatar: Icon(
                    Icons.public_rounded,
                    size: 18,
                    color: filter.includeNationwide ? AppTheme.teal : AppTheme.textSecondary,
                  ),
                  label: const Text('Nationwide'),
                  selected: filter.includeNationwide,
                  onSelected: (v) => controller.updateFilter(
                    filter.copyWith(includeNationwide: v),
                  ),
                ),
                const SizedBox(width: 8),
                Container(width: 1, margin: const EdgeInsets.symmetric(vertical: 6), color: AppTheme.hairline),
                const SizedBox(width: 8),
                ...services.map(
                  (service) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      avatar: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: serviceColor(service), shape: BoxShape.circle),
                      ),
                      label: Text(service),
                      selected: filter.serviceType == service,
                      onSelected: (v) => controller.updateFilter(
                        filter.copyWith(
                          serviceType: v ? service : null,
                          clearService: !v,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: RegionPicker(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              children: [
                Text(
                  formatCount(controller.total),
                  style: AppTheme.mono(size: 13.5, weight: FontWeight.w700, color: AppTheme.teal),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    filter.repeatersOnly ? 'repeaters' : 'channels',
                    style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                  ),
                ),
                if (controller.selectedCounty != null || controller.selectedState != null)
                  Flexible(
                    child: Text(
                      controller.selectedCounty != null
                          ? '${controller.selectedCounty!.name}, ${controller.selectedCounty!.stateCode}'
                          : controller.selectedState!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: controller.loading && controller.page.isEmpty
                ? const _LoadingList()
                : controller.page.isEmpty
                    ? EmptyState(
                        icon: Icons.travel_explore_rounded,
                        title: 'No channels match',
                        message: filter.repeatersOnly
                            ? 'Try another search or state, or turn off Has PL tone.'
                            : 'Try another search, service or county.',
                      )
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.only(top: 2, bottom: 16),
                        itemCount: controller.page.length,
                        itemBuilder: (context, index) {
                          final record = controller.page[index];
                          return FrequencyTile(
                            record: record,
                            onTap: () => showFrequencyDetail(context, record),
                            onFavorite: () => controller.toggleFavorite(record),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _ExploreHero extends StatelessWidget {
  const _ExploreHero({
    required this.controller,
    required this.search,
    required this.onSubmit,
    required this.onClear,
    required this.onChanged,
  });

  final AppController controller;
  final TextEditingController search;
  final ValueChanged<String> onSubmit;
  final VoidCallback onClear;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: WaveGradientBackground(
        waveAlignment: 0.78,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const AppLogo(size: 40, glow: true),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'RADIO ATLAS',
                            style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 2.2,
                              fontWeight: FontWeight.w700,
                              color: Color.lerp(AppTheme.teal, AppTheme.textPrimary, 0.55),
                            ),
                          ),
                          Text(
                            'Explore',
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Radio presets',
                      style: IconButton.styleFrom(
                        backgroundColor: AppTheme.hairline,
                        foregroundColor: AppTheme.textPrimary,
                      ),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const PresetsPage()),
                        );
                      },
                      icon: const Icon(Icons.tune_rounded),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextField(
                    controller: search,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded, color: AppTheme.cyan),
                      hintText: 'Agency, callsign, city or 155.34',
                      fillColor: AppTheme.glass.withValues(alpha: 0.94),
                      hintStyle: TextStyle(color: AppTheme.textSecondary),
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: onClear,
                            ),
                    ),
                    onChanged: (_) => onChanged(),
                    onSubmitted: onSubmit,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingList extends StatelessWidget {
  const _LoadingList();

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.only(top: 2),
      itemCount: 6,
      itemBuilder: (_, i) => Container(
        height: 104,
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: AppTheme.card.withValues(alpha: 0.7 - i * 0.08),
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(color: AppTheme.hairline),
        ),
      ),
    );
  }
}
