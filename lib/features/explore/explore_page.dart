import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_controller.dart';
import '../../core/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/frequency_tile.dart';
import '../../widgets/filter_bar.dart';
import '../../widgets/ui_kit.dart';
import '../../widgets/wave_background.dart';
import '../detail/frequency_detail_sheet.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});

  /// Maximum rows loaded while restoring a saved scroll offset (50 pages of 40).
  static const int maxRestoreRows = 2000;

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late AppController _controller;
  bool _restoringScroll = false;
  bool _restoreCancelled = false;

  @override
  void initState() {
    super.initState();
    final controller = _controller = context.read<AppController>();
    // Show the restored search text.
    _search.text = controller.filter.text ?? '';
    final savedOffset = controller.takeExploreScroll();
    _restoringScroll = savedOffset != null && savedOffset > 0;
    _scroll.addListener(() {
      // Keep the saved position until the restore has reached it.
      if (_restoringScroll) return;
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 240) {
        context.read<AppController>().loadMore();
      }
      context.read<AppController>().rememberExploreScroll(
        _scroll.position.pixels,
      );
    });
    if (_restoringScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _restoreScroll(savedOffset!);
      });
    }
  }

  /// Flutter may keep the previous estimated scroll extent while additional
  /// rows are appended to a list that is still at the top. Estimate the
  /// available extent from the tiles that have actually been laid out.
  double _availableScrollExtent() {
    final position = _scroll.position;
    var height = 0.0;
    var count = 0;
    void visit(Element element) {
      if (element.widget is FrequencyTile) {
        final box = element.findRenderObject();
        if (box is RenderBox && box.hasSize) {
          height += box.size.height;
          count++;
        }
        return;
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);
    if (count == 0) return position.maxScrollExtent;
    final estimated =
        height / count * _controller.page.length - position.viewportDimension;
    return estimated > position.maxScrollExtent
        ? estimated
        : position.maxScrollExtent;
  }

  Future<void> _nextFrame() {
    WidgetsBinding.instance.scheduleFrame();
    return WidgetsBinding.instance.endOfFrame;
  }

  void _cancelScrollRestore() {
    if (!_restoringScroll) return;
    _restoreCancelled = true;
    _restoringScroll = false;
  }

  /// Loads further pages until the list reaches [savedOffset], hits
  /// [ExplorePage.maxRestoreRows], or runs out of rows, then jumps once.
  /// Cancels immediately if the user starts scrolling.
  Future<void> _restoreScroll(double savedOffset) async {
    final controller = _controller;
    while (mounted && !_restoreCancelled && controller.loading) {
      await _nextFrame();
    }
    if (!mounted || _restoreCancelled) return;

    while (mounted && !_restoreCancelled && _scroll.hasClients) {
      if (_availableScrollExtent() >= savedOffset) break;
      if (controller.page.length >= controller.total) break;
      if (controller.page.length >= ExplorePage.maxRestoreRows) break;
      final before = controller.page.length;
      await controller.loadMore();
      if (!mounted || _restoreCancelled) return;
      await _nextFrame();
      if (!mounted || _restoreCancelled) return;
      if (controller.page.length <= before) break;
    }
    if (!mounted || _restoreCancelled) return;

    if (_scroll.hasClients) {
      // Ensure newly loaded rows are present before restoring the position.
      await _nextFrame();
      if (!mounted || _restoreCancelled) return;
      if (_scroll.hasClients) {
        // Jump to the requested offset so Flutter lays out the newly appended
        // rows; if the list is shorter, clamp below once layout settles.
        _scroll.jumpTo(savedOffset);
        await _nextFrame();
        if (!mounted || _restoreCancelled) return;

        // Tile heights vary. If the estimate was short, load a little more up
        // to the row cap.
        while (mounted &&
            !_restoreCancelled &&
            _scroll.hasClients &&
            _scroll.position.maxScrollExtent + 0.5 < savedOffset &&
            controller.page.length < controller.total &&
            controller.page.length < ExplorePage.maxRestoreRows) {
          final before = controller.page.length;
          await controller.loadMore();
          if (!mounted || _restoreCancelled) return;
          await _nextFrame();
          if (!mounted || _restoreCancelled) return;
          if (controller.page.length <= before) break;
          _scroll.jumpTo(savedOffset);
          await _nextFrame();
          if (!mounted || _restoreCancelled) return;
        }

        if (_scroll.hasClients) {
          final clamped = savedOffset.clamp(
            0.0,
            _scroll.position.maxScrollExtent,
          );
          if ((_scroll.position.pixels - clamped).abs() > 0.5) {
            _scroll.jumpTo(clamped);
            await _nextFrame();
            if (!mounted || _restoreCancelled) return;
          }
        }
      }
    }
    if (_restoreCancelled) return;
    _restoringScroll = false;
    if (_scroll.hasClients) {
      controller.rememberExploreScroll(_scroll.position.pixels);
    }
  }

  @override
  void dispose() {
    if (_restoringScroll) _controller.deferExploreScrollRestore();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _regionLabel(AppController controller) {
    final counties = controller.selectedCounties;
    final labels = counties.isNotEmpty
        ? [
            for (final c in counties) '${c.name}, ${c.stateCode}',
            // States included in full alongside the chosen counties.
            for (final s in controller.selectedStates)
              if (!counties.any((c) => c.stateCode == s.code)) s.name,
          ]
        : [for (final s in controller.selectedStates) s.name];
    return labels.length == 1
        ? labels.first
        : '${labels.first} + ${labels.length - 1} more';
  }

  void _submitSearch(AppController controller, String value) {
    controller.updateFilter(
      controller.filter.copyWith(text: value, clearText: value.trim().isEmpty),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final filter = controller.filter;
    return Scaffold(
      // The Filters sheet handles the keyboard itself.
      resizeToAvoidBottomInset: false,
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
          const AtlasFilterBar(
            showNationwide: true,
            // The space between the search box and the bar is split equally
            // on either side of the header gradient's bottom edge.
            topSpacing: AppTheme.sectionGap / 2,
            bottomSpacing: 0,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.pageInset,
              AppTheme.sectionGap,
              AppTheme.pageInset,
              AppTheme.sectionGap - FrequencyTile.verticalPadding,
            ),
            child: Row(
              key: ValueKey('explore-count'),
              children: [
                Text(
                  formatCount(controller.total),
                  style: AppTheme.mono(
                    size: 13.5,
                    weight: FontWeight.w700,
                    color: AppTheme.teal,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    filter.repeatersOnly ? 'repeaters' : 'channels',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
                if (controller.selectedCounties.isNotEmpty ||
                    controller.selectedStates.isNotEmpty)
                  Flexible(
                    child: Text(
                      _regionLabel(controller),
                      key: const ValueKey('explore-region-label'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (controller.searchOutsideRegion != null)
            Padding(
              key: const ValueKey('explore-outside-state-hint'),
              padding: const EdgeInsets.fromLTRB(
                AppTheme.pageInset,
                8,
                AppTheme.pageInset,
                0,
              ),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                    controller.searchingAcrossStates
                        ? 'Searching all states for ${controller.searchOutsideRegion}. Your location filters are unchanged.'
                        : '${controller.searchOutsideRegion} is outside your State filter.',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                  TextButton(
                    key: const ValueKey('explore-search-all-states'),
                    onPressed: () => controller.setSearchAcrossStates(
                      !controller.searchingAcrossStates,
                    ),
                    child: Text(
                      controller.searchingAcrossStates
                          ? 'Undo'
                          : 'Search all states?',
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
                : NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (_restoringScroll &&
                          ((notification is UserScrollNotification &&
                                  notification.direction !=
                                      ScrollDirection.idle) ||
                              (notification is ScrollStartNotification &&
                                  notification.dragDetails != null))) {
                        _cancelScrollRestore();
                      }
                      return false;
                    },
                    child: ClipRect(
                      child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.only(top: 0, bottom: 16),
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
            padding: const EdgeInsets.fromLTRB(
              AppTheme.pageInset,
              10,
              AppTheme.pageInset,
              AppTheme.sectionGap / 2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  key: const ValueKey('explore-header'),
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
                              color: Color.lerp(
                                AppTheme.teal,
                                AppTheme.textPrimary,
                                0.55,
                              ),
                            ),
                          ),
                          Text(
                            'Explore',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTheme.sectionGap),
                TextField(
                  key: const ValueKey('explore-search'),
                  controller: search,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: AppTheme.cyan,
                    ),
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
      padding: const EdgeInsets.only(
        top: AppTheme.sectionGap - FrequencyTile.verticalPadding,
      ),
      itemCount: 6,
      itemBuilder: (_, i) => Container(
        height: 104,
        margin: const EdgeInsets.symmetric(
          horizontal: AppTheme.pageInset,
          vertical: FrequencyTile.verticalPadding,
        ),
        decoration: BoxDecoration(
          color: AppTheme.card.withValues(alpha: 0.7 - i * 0.08),
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(color: AppTheme.hairline),
        ),
      ),
    );
  }
}
