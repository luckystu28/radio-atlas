import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_controller.dart';
import '../../core/formatters.dart';
import '../../core/rf/repeater_info.dart';
import '../../core/geo/geo_math.dart';
import '../../core/theme/app_theme.dart';
import '../../data/db/app_database.dart';
import '../../data/models/query_filter.dart';
import '../../data/packs/map_style.dart';
import '../../widgets/frequency_tile.dart';
import '../../widgets/filter_bar.dart';
import '../../widgets/ui_kit.dart';
import '../../data/models/frequency_record.dart';
import '../detail/frequency_detail_sheet.dart';
import 'cached_tile_provider.dart';

class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  static const _stateZoom = 5.8;
  static const _siteZoom = 8.6;

  final MapController _map = MapController();
  Timer? _debounce;
  bool _ready = false;
  FrequencyQuery? _shownFilter;
  String? _shownRegion;
  bool _regionSeen = false;
  List<SiteGroup> _sites = [];
  List<_Bubble> _bubbles = [];

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onReady() {
    _ready = true;
    final controller = context.read<AppController>();
    final region =
        controller.regionKey;
    // The page is recreated when switching tabs, so compare with the region
    // the camera showed the last time Map was open.
    final changedWhileAway =
        controller.mapCameraRegion != null &&
        controller.mapCameraRegion != region;
    if (changedWhileAway ||
        (controller.mapCenter == null && controller.selectedState != null)) {
      _jumpToRegion();
    }
    controller.mapCameraRegion = region;
    _shownRegion = region;
    _reload();
    unawaited(
      _locate(
        move: controller.mapCenter == null && controller.selectedState == null,
      ),
    );
  }

  Future<void> _locate({required bool move}) async {
    final controller = context.read<AppController>();
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      controller.setUserLocation(GeoPoint(pos.latitude, pos.longitude));
      if (move && mounted) {
        _map.move(LatLng(pos.latitude, pos.longitude), 10);
        _reload();
      }
    } catch (_) {
      // GPS off or unavailable: the map still works from the dropped pin.
    }
  }

  void _jumpToRegion() {
    final controller = context.read<AppController>();
    final bounds = controller.selectedBounds;
    if (!_ready) return;
    controller.mapCameraRegion =
        controller.regionKey;
    if (bounds == null) {
      _map.move(const LatLng(39.5, -98.35), 3.6);
    } else {
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds(
            LatLng(bounds.minLat, bounds.minLon),
            LatLng(bounds.maxLat, bounds.maxLon),
          ),
          padding: const EdgeInsets.all(24),
          maxZoom: 13,
        ),
      );
    }
    _reload();
  }

  void _reload() {
    if (!mounted || !_ready) return;
    final controller = context.read<AppController>();
    final camera = _map.camera;
    controller.rememberCamera(
      GeoPoint(camera.center.latitude, camera.center.longitude),
      camera.zoom,
    );
    final view = GeoBounds(
      minLat: camera.visibleBounds.south,
      maxLat: camera.visibleBounds.north,
      minLon: camera.visibleBounds.west,
      maxLon: camera.visibleBounds.east,
    );
    var sites = <SiteGroup>[];
    var bubbles = <_Bubble>[];
    if (camera.zoom >= _siteZoom ||
        controller.filter.counties.isNotEmpty ||
        controller.filter.receivableOnly) {
      sites = controller.sitesIn(view);
    } else {
      final counts = controller.countyCounts();
      if (camera.zoom >= _stateZoom) {
        for (final county in controller.services.counties) {
          final n = counts[county.countyFips] ?? 0;
          if (n == 0 || !view.contains(county.latitude, county.longitude)) {
            continue;
          }
          bubbles.add(
            _Bubble(county.name, county.latitude, county.longitude, n),
          );
        }
      } else {
        controller.services.index.countiesByState.forEach((code, counties) {
          final n = counties.fold(
            0,
            (sum, c) => sum + (counts[c.countyFips] ?? 0),
          );
          if (n == 0) return;
          final lat =
              counties.fold(0.0, (s, c) => s + c.latitude) / counties.length;
          final lon =
              counties.fold(0.0, (s, c) => s + c.longitude) / counties.length;
          bubbles.add(_Bubble(code, lat, lon, n));
        });
      }
    }
    bubbles = _mergeOverlaps(bubbles, camera);
    setState(() {
      _shownFilter = controller.filter;
      _sites = sites;
      _bubbles = bubbles;
    });
  }

  /// Adds together bubbles that would sit on top of each other.
  List<_Bubble> _mergeOverlaps(List<_Bubble> bubbles, MapCamera camera) {
    final kept = <(_Bubble, Offset)>[];
    for (final b in bubbles..sort((a, b) => b.count.compareTo(a.count))) {
      final at = camera.projectAtZoom(LatLng(b.latitude, b.longitude));
      final hit = kept.indexWhere(
        (k) => (k.$2.dx - at.dx).abs() < 54 && (k.$2.dy - at.dy).abs() < 36,
      );
      if (hit < 0) {
        kept.add((b, at));
      } else {
        final (main, spot) = kept[hit];
        kept[hit] = (
          _Bubble(
            main.name.endsWith(' area') ? main.name : '${main.name} area',
            main.latitude,
            main.longitude,
            main.count + b.count,
          ),
          spot,
        );
      }
    }
    return [for (final (b, _) in kept) b];
  }

  Future<void> _openSite(SiteGroup site) async {
    final controller = context.read<AppController>();
    controller.select(site.sample);
    if (site.count == 1) return showFrequencyDetail(context, site.sample);
    final records = controller.channelsAt(site);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      builder: (sheet) => SizedBox(
        height: MediaQuery.sizeOf(sheet).height * 0.6,
        child: Column(
          children: [
            const SizedBox(height: 10),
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
            ListTile(
              title: Text(
                '${formatCount(records.length)} channels at this site',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              trailing: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(sheet),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: records.length,
                itemBuilder: (_, i) => FrequencyTile(
                  record: records[i],
                  onTap: () {
                    controller.select(records[i]);
                    showFrequencyDetail(sheet, records[i]);
                  },
                  onFavorite: null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    if (_ready && !identical(_shownFilter, controller.filter)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
    }
    // State/County now live in the Filters sheet: jump the camera when they change.
    final region =
        controller.regionKey;
    if (!_regionSeen) {
      _regionSeen = true;
      _shownRegion = region;
    } else if (_shownRegion != region) {
      _shownRegion = region;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _ready) _jumpToRegion();
      });
    }
    final selected = controller.selected;
    final range = selected == null ? null : controller.rangeFor(selected);
    final style = controller.mapStyle;
    final placeholder = controller.services.usePlaceholderTiles;
    final cache = controller.services.tileCache;
    final center = controller.mapCenter ?? const GeoPoint(39.5, -98.35);

    TileLayer tiles({bool labels = false}) => TileLayer(
      key: ValueKey('${style.name}-$labels'),
      urlTemplate: style.url,
      userAgentPackageName: 'com.radioatlas.radio_atlas',
      maxNativeZoom: style.maxNativeZoom,
      tileProvider: placeholder
          ? PlaceholderTileProvider()
          : CachedTileProvider(cache, style, labels: labels),
    );

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: WaveAppBar(
        title: 'Map',
        showLogo: true,
        intensity: 0.6,
        actions: [
          if (MapStyle.values.length > 1)
            MapLayerPicker<MapStyle>(
              styles: MapStyle.values,
              selected: style,
              labelOf: (s) => s.label,
              onSelected: controller.setMapStyle,
            ),
          IconButton(
            tooltip: 'Go to my location',
            onPressed: () => _locate(move: true),
            icon: const Icon(Icons.my_location),
          ),
        ],
      ),
      body: Column(
        children: [
          const AtlasFilterBar(
            showNationwide: false,
            showMapControls: true,
          ),

          ValueListenableBuilder<String?>(
            valueListenable: cache.problem,
            builder: (_, problem, _) =>
                problem == null || controller.strictOffline
                ? const SizedBox.shrink()
                : Container(
                    width: double.infinity,
                    color: const Color(0xFF3D2A00),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTheme.pageInset,
                      vertical: 6,
                    ),
                    child: Text(problem),
                  ),
          ),
          Expanded(
            child: ClipRect(
              key: const ValueKey('map-viewport'),
              clipBehavior: Clip.hardEdge,
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: _map,
                      options: MapOptions(
                        initialCenter: LatLng(center.latitude, center.longitude),
                        initialZoom: controller.mapZoom,
                        minZoom: 3,
                        maxZoom: 18,
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                        ),
                        onMapReady: () =>
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) _onReady();
                            }),
                        onTap: (tap, latlng) => controller.setDroppedPin(
                          GeoPoint(latlng.latitude, latlng.longitude),
                        ),
                        onPositionChanged: (camera, gesture) {
                          _debounce?.cancel();
                          _debounce = Timer(
                            const Duration(milliseconds: 180),
                            _reload,
                          );
                        },
                      ),
                      children: [
                        tiles(),
                        if (selected != null &&
                            selected.hasLocation &&
                            range != null)
                          CircleLayer(
                            circles: [
                              for (final (km, color) in [
                                (range.fringeKm, Colors.orange),
                                (range.reliableKm, Colors.lightGreen),
                                (range.strongKm, AppTheme.accent),
                              ])
                                CircleMarker(
                                  point: LatLng(
                                    selected.latitude!,
                                    selected.longitude!,
                                  ),
                                  radius: km * 1000,
                                  useRadiusInMeter: true,
                                  color: color.withValues(alpha: 0.14),
                                  borderColor: color,
                                  borderStrokeWidth: 1.5,
                                ),
                            ],
                          ),
                        if (controller.hasObserver)
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: LatLng(
                                  controller.observer.latitude,
                                  controller.observer.longitude,
                                ),
                                width: 32,
                                height: 32,
                                child: Icon(
                                  Icons.person_pin_circle,
                                  color: AppTheme.amber,
                                  size: 32,
                                ),
                              ),
                            ],
                          ),
                        if (_bubbles.isNotEmpty)
                          MarkerLayer(
                            markers: [
                              for (final b in _bubbles)
                                Marker(
                                  point: LatLng(b.latitude, b.longitude),
                                  width: 52,
                                  height: 34,
                                  child: GestureDetector(
                                    onTap: () {
                                      final next = _map.camera.zoom + 1.6;
                                      final zoom = _map.camera.zoom < _stateZoom
                                          ? 6.6
                                          : next;
                                      _map.move(
                                        LatLng(b.latitude, b.longitude),
                                        zoom,
                                      );
                                    },
                                    child: _CountBubble(
                                      text: formatShort(b.count),
                                      label:
                                          '${b.name}: ${formatCount(b.count)} channels',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        if (_sites.isNotEmpty)
                          MarkerClusterLayerWidget(
                            options: MarkerClusterLayerOptions(
                              maxClusterRadius: 48,
                              size: const Size(44, 34),
                              disableClusteringAtZoom: 15,
                              markers: [
                                for (final site in _sites)
                                  Marker(
                                    point: LatLng(
                                      site.sample.latitude!,
                                      site.sample.longitude!,
                                    ),
                                    width: 36,
                                    height: 36,
                                    child: GestureDetector(
                                      onTap: () => _openSite(site),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: AppTheme.background,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          Icons.cell_tower,
                                          size: 22,
                                          color: site.mixed
                                              ? Colors.white
                                              : serviceColor(
                                                  site.sample.serviceType,
                                                ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                              builder: (context, markers) => _CountBubble(
                                text: '${markers.length}',
                                label: '${markers.length} sites',
                              ),
                            ),
                          ),
                      ],
                    ),
                    Positioned(
                      left: 0,
                      bottom: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Text(
                          ' Map: ${style.attribution}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white,
                            backgroundColor: Color(0xAA0B1220),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
            ),
          ),
          if (selected != null)
            _SelectedChannelBar(
              record: selected,
              rangeText: range == null
                  ? selected.serviceType
                  : 'Est. range · Strong ${formatKm(range.strongKm)} · Reliable ${formatKm(range.reliableKm)} · Fringe ${formatKm(range.fringeKm)}',
              onClear: () => controller.select(null),
              onTap: () => showFrequencyDetail(context, selected),
            ),
        ],
      ),
    );
  }
}

class _Bubble {
  const _Bubble(this.name, this.latitude, this.longitude, this.count);
  final String name;
  final double latitude;
  final double longitude;
  final int count;
}

class _CountBubble extends StatelessWidget {
  const _CountBubble({required this.text, required this.label});
  final String text;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: AppTheme.accentGradient,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: AppTheme.background, width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: Color(0x55000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          text,
          maxLines: 1,
          style: TextStyle(
            color: AppTheme.onAccent,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// Selected channel summary under the map, with a light gradient accent.
class _SelectedChannelBar extends StatelessWidget {
  const _SelectedChannelBar({
    required this.record,
    required this.rangeText,
    required this.onClear,
    required this.onTap,
  });

  final FrequencyRecord record;
  final String rangeText;
  final VoidCallback onClear;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = serviceColor(record.serviceType);
    return Material(
      color: AppTheme.surface,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: AppTheme.hairline)),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppTheme.pageInset,
            10,
            AppTheme.pageInset,
            10,
          ),
          child: Row(
            key: const ValueKey('map-selected-channel-content'),
            children: [
              Container(
                width: 4,
                height: 40,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [color, color.withValues(alpha: 0.4)],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          formatFrequency(record.frequencyHz),
                          style: AppTheme.mono(
                            size: 15,
                            weight: FontWeight.w700,
                            color: AppTheme.teal,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            record.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      rangeText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    if (RepeaterInfo.isRepeater(record))
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          [
                            if (RepeaterInfo.offsetLabel(record) != null)
                              RepeaterInfo.offsetLabel(record) == 'Simplex'
                                  ? 'Simplex'
                                  : 'Offset ${RepeaterInfo.offsetLabel(record)}',
                            RepeaterTones.of(record).cardLabel ??
                                'No PL tone listed',
                          ].join(' · '),
                          key: const ValueKey('map-repeater-tones'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.mono(
                            size: 12.5,
                            weight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Clear selection',
                icon: const Icon(Icons.close_rounded),
                onPressed: onClear,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lets the user choose a basemap only when there is more than one.
class MapLayerPicker<T> extends StatelessWidget {
  const MapLayerPicker({
    super.key,
    required this.styles,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final List<T> styles;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    if (styles.length < 2) return const SizedBox.shrink();
    return PopupMenuButton<T>(
      tooltip: 'Map style',
      icon: const Icon(Icons.layers),
      initialValue: styles.contains(selected) ? selected : null,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final s in styles)
          CheckedPopupMenuItem<T>(
            value: s,
            checked: s == selected,
            child: Text(labelOf(s)),
          ),
      ],
    );
  }
}
