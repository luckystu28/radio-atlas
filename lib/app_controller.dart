import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_services.dart';
import 'core/geo/geo_math.dart';
import 'core/network/connectivity_probe.dart';
import 'core/theme/app_theme.dart';
import 'core/rf/propagation.dart';
import 'core/rf/receiver_profile.dart';
import 'core/rf/repeater_info.dart';
import 'data/importers/csv_importer.dart';
import 'features/legal/terms.dart';
import 'data/importers/json_importer.dart';
import 'data/importers/sqlite_importer.dart';
import 'data/catalog/bundled_catalog.dart';
import 'data/catalog/catalog_seeder.dart';
import 'data/catalog/catalog_update_service.dart';
import 'data/catalog/state_pack_downloader.dart';
import 'data/db/app_database.dart';
import 'data/db/city_query.dart';
import 'data/models/frequency_record.dart';
import 'data/models/pack_info.dart';
import 'data/models/query_filter.dart';
import 'data/packs/map_style.dart';
import 'data/presets/preset_generator.dart';
import 'data/presets/preset_importer.dart';
import 'data/presets/preset_models.dart';
import 'data/view/last_view_state.dart';

class AppController extends ChangeNotifier {
  AppController(this.services);

  final AppServices services;

  FrequencyQuery filter = const FrequencyQuery(limit: 40);
  List<FrequencyRecord> page = [];
  int total = 0;
  bool loading = false;
  String? error;
  FrequencyRecord? selected;
  GeoPoint? userLocation;
  GeoPoint? droppedPin;
  ReceiverProfile receiver = ReceiverProfile.handheld;
  TerrainPreset terrain = TerrainPreset.suburban;
  bool strictOffline = false;
  StorageBreakdown? storage;
  List<PackInfo> packs = [];
  GeneratedPreset? lastPreset;
  PresetOptions presetOptions = const PresetOptions();
  PresetSourceKind presetSource = PresetSourceKind.currentFilter;
  String? lastExportPath;
  CatalogUpdateResult? lastCatalogUpdate;
  bool catalogUpdateBusy = false;
  CatalogAutoUpdateMode autoUpdateMode = CatalogAutoUpdateMode.wifiOnly;
  Set<String> loadedStates = const {};
  Set<String> deferredStates = const {};
  bool deferredCatalogUpdate = false;
  String? restoredFilterNotice;

  static const autoUpdateModeKey = 'catalog_auto_update_mode';
  static const deferredStatesKey = 'deferred_catalog_states';
  static const deferredUpdateKey = 'deferred_catalog_update';

  GeoPoint get observer =>
      droppedPin ?? userLocation ?? const GeoPoint(39.8283, -98.5795);

  // --- remember last view ---------------------------------------------------

  static const rememberLastViewKey = 'remember_last_view';
  static const lastViewKey = 'last_view_state';
  static const _saveDelay = Duration(milliseconds: 400);

  /// Settings toggle "Remember last view and filters" (default on).
  bool rememberLastView = true;

  /// Bottom-nav tab to show: restored on launch, then kept up to date.
  int lastTab = 0;

  /// Explore list offset, restored once when Explore first opens.
  double? exploreScroll;
  bool _exploreScrollRestored = false;
  Timer? _saveTimer;
  bool _viewReady = false;

  /// Widget tests share one process and one mock preference store, so saved
  /// views would leak between tests. Restore tests opt in with this flag.
  @visibleForTesting
  static bool debugPersistenceInTests = false;

  static bool get _persistenceAllowed =>
      debugPersistenceInTests ||
      !Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> init() async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      strictOffline = prefs.getBool('strict_offline') ?? false;
      final savedMapStyle = prefs.getString('map_style');
      mapStyle = MapStyle.byName(savedMapStyle);
      if (savedMapStyle != null && savedMapStyle != mapStyle.name) {
        await prefs.setString('map_style', mapStyle.name);
      }
      themeId = prefs.getString('theme_id') ?? AtlasThemeSpec.sunset.id;
      brightnessPreference = BrightnessPreference.byName(
        prefs.getString('brightness_pref'),
      );
      rememberLastView = prefs.getBool(rememberLastViewKey) ?? true;
      autoUpdateMode = CatalogAutoUpdateMode.fromStorage(
        prefs.getString(autoUpdateModeKey),
      );
      deferredStates = (prefs.getStringList(deferredStatesKey) ?? const [])
          .map((s) => s.toUpperCase())
          .where(isValidStateCode)
          .toSet();
      deferredCatalogUpdate = prefs.getBool(deferredUpdateKey) ?? false;
    } catch (_) {
      strictOffline = false;
    }
    loadedStates = services.db.loadedStates().toSet();
    applyTheme();
    services.networkGate.strictOffline = strictOffline;
    // Apply the saved view once, before the first query and first build.
    if (!_persistenceAllowed) {
      rememberLastView = false;
    } else if (rememberLastView && prefs != null) {
      _restoreLastView(prefs);
    } else if (prefs != null) {
      try {
        await prefs.remove(lastViewKey);
      } catch (_) {}
    }
    _viewReady = true;
    addListener(_scheduleSave);
    await refresh();
    packs = services.packManager.catalog();
    storage = services.packManager.storageBreakdown();
    if (!services.needsFirstLaunchSetup) {
      // Offline-first freshness: fire-and-forget; respects Strict Offline and
      // autoUpdateMode (never downloads in background on mobile unless allowed).
      // ignore: unawaited_futures
      _runDeferredWifiWorkAndUpdate();
    }
  }

  Future<void> _runDeferredWifiWorkAndUpdate() async {
    if (!await Terms.isAccepted()) return;
    await processDeferredWifiDownloads();
    await checkCatalogUpdate();
  }

  /// Starts the normal background update checks once the user has agreed.
  Future<void> onTermsAccepted() async {
    if (!services.needsFirstLaunchSetup) {
      await _runDeferredWifiWorkAndUpdate();
    }
  }

  void _restoreLastView(SharedPreferences prefs) {
    String? raw;
    try {
      raw = prefs.getString(lastViewKey);
    } catch (_) {
      return;
    }
    final saved = LastViewState.decode(
      raw,
      stateExists: (code) => services.states.any((s) => s.code == code),
      countyState: (fips) => services.index.byFips[fips]?.stateCode,
    );
    if (saved == null) return;
    var restored = saved.filter;
    if (loadedStates.isNotEmpty && restored.stateCodes.isNotEmpty) {
      final keptStates = restored.stateCodes
          .where(loadedStates.contains)
          .toList();
      final dropped = restored.stateCodes
          .where((s) => !loadedStates.contains(s))
          .toList();
      if (dropped.isNotEmpty) {
        final keptCounties = restored.countyFipsList
            .where(
              (fips) =>
                  loadedStates.contains(services.index.byFips[fips]?.stateCode),
            )
            .toList();
        restored = restored.copyWith(
          stateCodes: keptStates,
          clearState: keptStates.isEmpty,
          countyFipsList: keptCounties,
          clearCounty: keptCounties.isEmpty,
        );
        restoredFilterNotice =
            'Removed unloaded state${dropped.length == 1 ? '' : 's'} from saved filter: ${dropped.join(', ')}';
      }
    }
    filter = restored;
    lastTab = saved.tab;
    receiver = ReceiverProfile.byKind(saved.receiver);
    terrain = saved.terrain;
    final center = saved.mapCenter;
    if (center != null) {
      mapCenter = center;
      mapZoom = saved.mapZoom!;
      mapCameraRegion = saved.mapCameraRegion ?? regionKey;
    }
    exploreScroll = saved.exploreScroll;
  }

  void setLastTab(int index) {
    if (index == lastTab ||
        index < 0 ||
        index >= LastViewState.tabNames.length) {
      return;
    }
    lastTab = index;
    _scheduleSave();
  }

  void rememberExploreScroll(double offset) {
    if (!offset.isFinite || offset < 0) return;
    if (exploreScroll == offset) return;
    exploreScroll = offset;
    _scheduleSave();
  }

  /// Explore was closed before its saved scroll position was restored.
  void deferExploreScrollRestore() => _exploreScrollRestored = false;

  /// Saved Explore offset, returned only the first time it is asked for.
  double? takeExploreScroll() {
    if (_exploreScrollRestored) return null;
    _exploreScrollRestored = true;
    return exploreScroll;
  }

  void _scheduleSave() {
    if (!_viewReady || !rememberLastView || !_persistenceAllowed) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, () {
      unawaited(saveLastView());
    });
  }

  /// Writes the current view now (used by the debounce and on app pause).
  Future<void> saveLastView() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (!_viewReady || !_persistenceAllowed) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!rememberLastView) {
        await prefs.remove(lastViewKey);
        return;
      }
      await prefs.setString(lastViewKey, LastViewState.capture(this).encode());
    } catch (_) {}
  }

  Future<void> setRememberLastView(bool value) async {
    rememberLastView = value;
    if (!value) {
      _saveTimer?.cancel();
      _saveTimer = null;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(rememberLastViewKey, value);
      if (!value) await prefs.remove(lastViewKey);
    } catch (_) {}
    notifyListeners();
    if (value) _scheduleSave();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    removeListener(_scheduleSave);
    super.dispose();
  }

  // Temporary override for one Explore search. Never changes or saves filter.
  String? _searchAcrossStatesText;

  /// The submitted "City, ST" search when its state is outside the selected
  /// State/County filters; otherwise null.
  String? get searchOutsideRegion {
    final text = filter.text;
    if (text == null || text.trim().isEmpty) return null;
    final code = CityQueryParser.parse(text).stateCode;
    if (code == null) return null;
    final states = filter.states;
    final counties = selectedCounties;
    if (states.isEmpty && counties.isEmpty) return null;
    final included = counties.isEmpty
        ? states.contains(code)
        : counties.any((c) => c.stateCode == code) ||
              states.contains(code) &&
                  !counties.any((c) => c.stateCode == code);
    return included ? null : text.trim();
  }

  bool get searchingAcrossStates =>
      _searchAcrossStatesText != null &&
      _searchAcrossStatesText == filter.text &&
      searchOutsideRegion != null;

  FrequencyQuery get _exploreQuery => searchingAcrossStates
      ? filter.copyWith(clearState: true, clearCounty: true)
      : filter;

  void setSearchAcrossStates(bool enabled) {
    _searchAcrossStatesText = enabled && searchOutsideRegion != null
        ? filter.text
        : null;
    refresh();
  }

  Future<void> refresh() async {
    loading = true;
    error = null;
    _countyCounts = null;
    notifyListeners();
    try {
      services.saveFavoritesBackup();
      final result = services.db.query(
        _exploreQuery.copyWith(
          origin: observer,
          limit: filter.limit,
          offset: 0,
        ),
      );
      page = result.items;
      total = result.total;
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> loadMore() async {
    if (page.length >= total) return;
    final result = services.db.query(
      _exploreQuery.copyWith(
        origin: observer,
        offset: page.length,
        limit: filter.limit,
      ),
    );
    page = [...page, ...result.items];
    notifyListeners();
  }

  void updateFilter(FrequencyQuery next) {
    if (next.text != filter.text ||
        !listEquals(next.states, filter.states) ||
        !listEquals(next.counties, filter.counties)) {
      _searchAcrossStatesText = null;
    }
    filter = next;
    refresh();
  }

  void select(FrequencyRecord? record) {
    selected = record;
    notifyListeners();
  }

  void toggleFavorite(FrequencyRecord record) {
    if (record.id == null) return;
    services.db.setFavorite(record.id!, !record.isFavorite);
    refresh();
  }

  void setReceiver(ReceiverProfile profile) {
    receiver = profile;
    notifyListeners();
  }

  void setTerrain(TerrainPreset preset) {
    terrain = preset;
    notifyListeners();
  }

  void setUserLocation(GeoPoint point) {
    userLocation = point;
    if (filter.receivableOnly) {
      updateFilter(filter.copyWith());
    } else {
      notifyListeners();
    }
  }

  void setDroppedPin(GeoPoint? point) {
    droppedPin = point;
    if (filter.receivableOnly) {
      updateFilter(filter.copyWith());
    } else {
      notifyListeners();
    }
  }

  Future<void> setStrictOffline(bool value) async {
    strictOffline = value;
    services.networkGate.strictOffline = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('strict_offline', value);
    } catch (_) {}
    notifyListeners();
  }

  /// The range model covers VHF and up. AM broadcast, CB and HF travel by
  /// ground wave and skip, so they get no estimate.
  RangeEstimate? rangeFor(FrequencyRecord record) {
    if (!record.hasLocation || record.frequencyHz < 30e6) return null;
    return RfPropagation.estimateRanges(
      frequencyHz: record.frequencyHz,
      erpWatts: record.effectiveErpWatts,
      haatMeters: record.effectiveHaat,
      receiver: receiver,
      terrain: terrain,
      isRepeater: RepeaterInfo.isRepeater(record),
      usedDefaultErp: record.erpWatts == null,
      usedDefaultHaat: record.haatMeters == null,
      terrainEstimatedHaat: record.hasTerrainEstimatedHaat,
    );
  }

  LinkBudget? linkFor(FrequencyRecord record) {
    if (!record.hasLocation || record.frequencyHz < 30e6) return null;
    final tx = GeoPoint(record.latitude!, record.longitude!);
    final dist = GeoMath.distanceKm(observer, tx);
    final bearing = GeoMath.bearingDegrees(observer, tx);
    final pr = RfPropagation.receivedPowerDbm(
      distanceKm: dist,
      frequencyHz: record.frequencyHz,
      erpWatts: record.effectiveErpWatts,
      haatMeters: record.effectiveHaat,
      receiver: receiver,
      terrain: terrain,
    );
    final horizon = RfPropagation.radioHorizonKm(
      record.effectiveHaat,
      receiver.heightMeters,
    );
    return LinkBudget(
      distanceKm: dist,
      bearingDeg: bearing,
      pathLossDb: RfPropagation.pathLossDb(
        distanceKm: dist,
        freqMhz: record.frequencyMhz,
        txHeightM: record.effectiveHaat,
        rxHeightM: receiver.heightMeters,
        terrain: terrain,
      ),
      receivedPowerDbm: pr,
      reception: RfPropagation.classify(pr, receiver),
      withinHorizon: dist <= horizon,
    );
  }

  // --- region -------------------------------------------------------------

  List<StateRef> get selectedStates => [
    for (final code in filter.states)
      ...services.states.where((s) => s.code == code).take(1),
  ];

  List<CountyRef> get selectedCounties => [
    for (final fips in filter.counties) ?services.index.byFips[fips],
  ];

  StateRef? get selectedState => selectedStates.firstOrNull;

  CountyRef? get selectedCounty => selectedCounties.firstOrNull;

  String? stateOfCounty(String fips) => services.index.byFips[fips]?.stateCode;

  /// Stable key of the selected regions, used to detect map region changes.
  String get regionKey =>
      '${([...filter.states]..sort()).join(',')}|${([...filter.counties]..sort()).join(',')}';

  /// Map area covering every chosen county and every chosen state that has no
  /// chosen county, or null for the whole country.
  GeoBounds? get selectedBounds {
    final boxes = <GeoBounds>[];
    final counties = selectedCounties;
    for (final county in counties) {
      final b = services.packManager.boundsFor(county.packId);
      if (b != null) boxes.add(b);
    }
    for (final state in selectedStates) {
      if (counties.any((c) => c.stateCode == state.code)) continue;
      final b = services.packManager.boundsFor('state-${state.code}');
      if (b != null) boxes.add(b);
    }
    if (boxes.isEmpty) return null;
    return GeoBounds(
      minLat: boxes.map((b) => b.minLat).reduce((a, b) => a < b ? a : b),
      maxLat: boxes.map((b) => b.maxLat).reduce((a, b) => a > b ? a : b),
      minLon: boxes.map((b) => b.minLon).reduce((a, b) => a < b ? a : b),
      maxLon: boxes.map((b) => b.maxLon).reduce((a, b) => a > b ? a : b),
    );
  }

  /// Single-region selection kept for existing callers.
  void setRegion({String? stateCode, String? countyFips}) {
    setRegions(stateCodes: [?stateCode], countyFips: [?countyFips]);
  }

  /// Replaces the selected states and counties. Counties outside the selected
  /// states are dropped; a county chosen without its state adds that state.
  void setRegions({
    Iterable<String> stateCodes = const [],
    Iterable<String> countyFips = const [],
  }) {
    final states = <String>[];
    for (final code in stateCodes) {
      if (code.isNotEmpty && !states.contains(code)) states.add(code);
    }
    final counties = <String>[];
    for (final fips in countyFips) {
      final owner = stateOfCounty(fips);
      if (owner == null || counties.contains(fips)) continue;
      if (states.isEmpty || !states.contains(owner)) {
        if (stateCodes.isEmpty) {
          states.add(owner);
        } else {
          continue;
        }
      }
      counties.add(fips);
    }
    updateFilter(
      filter.copyWith(
        stateCodes: states,
        countyFipsList: counties,
        clearState: states.isEmpty,
        clearCounty: counties.isEmpty,
      ),
    );
  }

  void toggleState(String code) {
    final states = [...filter.states];
    var counties = [...filter.counties];
    if (states.remove(code)) {
      counties = counties.where((f) => stateOfCounty(f) != code).toList();
    } else {
      states.add(code);
    }
    setRegions(stateCodes: states, countyFips: counties);
  }

  void toggleCounty(String fips) {
    final counties = [...filter.counties];
    final states = [...filter.states];
    if (!counties.remove(fips)) {
      counties.add(fips);
      final owner = stateOfCounty(fips);
      if (owner != null && !states.contains(owner)) states.add(owner);
    }
    setRegions(stateCodes: states, countyFips: counties);
  }

  // --- map ------------------------------------------------------------------

  /// Topo until the user picks another style, independent of the app theme.
  MapStyle mapStyle = MapStyle.topo;

  // --- appearance -----------------------------------------------------------

  String themeId = AtlasThemeSpec.sunset.id;
  BrightnessPreference brightnessPreference = BrightnessPreference.dark;

  /// Brightness reported by the platform, updated by the app widget.
  Brightness platformBrightness = Brightness.dark;

  AtlasThemeSpec get themeSpec => AtlasThemeSpec.byId(themeId);

  Brightness get themeBrightness =>
      resolveBrightness(themeSpec, brightnessPreference, platformBrightness);

  AtlasPalette get activePalette => themeSpec.resolve(themeBrightness);

  void applyTheme() {
    AppTheme.apply(activePalette);
  }

  Future<void> setTheme(String id) async {
    themeId = AtlasThemeSpec.byId(id).id;
    applyTheme();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('theme_id', themeId);
    } catch (_) {}
  }

  Future<void> setBrightnessPreference(BrightnessPreference pref) async {
    brightnessPreference = pref;
    applyTheme();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('brightness_pref', pref.name);
    } catch (_) {}
  }

  void setPlatformBrightness(Brightness brightness) {
    if (brightness == platformBrightness) return;
    platformBrightness = brightness;
    applyTheme();
    notifyListeners();
  }

  GeoPoint? mapCenter;

  /// State/County that the remembered map camera was showing.
  String? mapCameraRegion;
  double mapZoom = 3.6;
  Map<String, int>? _countyCounts;

  bool get hasObserver => droppedPin != null || userLocation != null;

  void rememberCamera(GeoPoint center, double zoom) {
    mapCenter = center;
    mapZoom = zoom;
    _scheduleSave();
  }

  Future<void> setMapStyle(MapStyle style) async {
    mapStyle = style;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('map_style', style.name);
    } catch (_) {}
  }

  Map<String, int> countyCounts() =>
      _countyCounts ??= services.db.countsByCounty(filter);

  List<SiteGroup> sitesIn(GeoBounds view) {
    final sites = services.db.sites(
      view,
      filter.copyWith(includeNationwide: false),
    );
    if (!filter.receivableOnly) return sites;
    return [
      for (final site in sites)
        if (_withinFringe(site.sample)) site,
    ];
  }

  bool _withinFringe(FrequencyRecord record) {
    final range = rangeFor(record);
    if (range == null) return false;
    final tx = GeoPoint(record.latitude!, record.longitude!);
    return GeoMath.distanceKm(observer, tx) <= range.fringeKm;
  }

  /// Channels at one location. NOAA lists a transmitter once per county it
  /// serves, so repeats are folded together here.
  List<FrequencyRecord> channelsAt(SiteGroup site) {
    final seen = <String>{};
    return [
      for (final r in services.db.atSite(
        site.sample.latitude!,
        site.sample.longitude!,
        filter.copyWith(includeNationwide: false, receivableOnly: false),
      ))
        if (seen.add('${r.callsign}|${r.frequencyHz}')) r,
    ];
  }

  Future<void> clearMapTiles() async {
    await services.tileCache.clear();
    storage = services.packManager.storageBreakdown();
    services.db.clearPackTiles();
    packs = services.packManager.catalog();
    notifyListeners();
  }

  // --- packs ----------------------------------------------------------------

  Future<void> setAutoUpdateMode(CatalogAutoUpdateMode mode) async {
    if (autoUpdateMode == mode) return;
    autoUpdateMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(autoUpdateModeKey, mode.storageValue);
    } catch (_) {}
  }

  Future<void> deferStatesToWifi(Iterable<String> codes) async {
    deferredStates = {...deferredStates, ...codes.map(normalizeStateCode)};
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        deferredStatesKey,
        deferredStates.toList()..sort(),
      );
    } catch (_) {}
  }

  Future<void> deferCatalogUpdateToWifi() async {
    deferredCatalogUpdate = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(deferredUpdateKey, true);
    } catch (_) {}
  }

  void dismissRestoredFilterNotice() {
    if (restoredFilterNotice == null) return;
    restoredFilterNotice = null;
    notifyListeners();
  }

  Future<NetworkStatus> checkNetworkStatus() =>
      services.connectivityProbe.check();

  /// Runs any downloads previously deferred to Wi-Fi once on unmetered Wi-Fi.
  Future<void> processDeferredWifiDownloads() async {
    if (strictOffline) return;
    if (!await Terms.isAccepted()) return;
    if (deferredStates.isEmpty && !deferredCatalogUpdate) return;
    final status = await services.connectivityProbe.check();
    if (!status.isOnline || status.isMobileOrMetered) return;

    if (deferredStates.isNotEmpty) {
      final toInstall = deferredStates.toList()..sort();
      try {
        for (final code in toInstall) {
          await installPack('state-$code');
        }
        deferredStates = const {};
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(deferredStatesKey);
        } catch (_) {}
        notifyListeners();
      } catch (_) {}
    }

    if (deferredCatalogUpdate) {
      final res = await checkCatalogUpdate(manual: true);
      if (res.outcome == CatalogUpdateOutcome.updated ||
          res.outcome == CatalogUpdateOutcome.upToDate) {
        deferredCatalogUpdate = false;
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool(deferredUpdateKey, false);
        } catch (_) {}
        notifyListeners();
      }
    }
  }

  /// Completes first-launch setup by downloading [stateCodes] (or continuing
  /// with nationwide-only if empty) and seeding the local SQLite database.
  Future<void> completeFirstLaunchSetup(
    List<String> stateCodes, {
    CatalogManifest? manifest,
    void Function(CatalogDownloadProgress progress)? onDownloadProgress,
    void Function(SeedProgress progress)? onSeedProgress,
  }) async {
    final normalized =
        stateCodes
            .map(normalizeStateCode)
            .where((c) => c != nationwideState)
            .toSet()
            .toList()
          ..sort();

    if (normalized.isEmpty) {
      await CatalogSeeder.seedSelectedStatesInBackground(
        services.db,
        services.index,
        const [],
        services.loadState,
        onProgress: onSeedProgress,
      );
    } else {
      final resolvedManifest =
          manifest ?? await services.downloader.fetchManifest();
      final files = await services.downloader.downloadStates(
        normalized,
        manifest: resolvedManifest,
        index: services.index,
        onProgress: onDownloadProgress,
      );
      await CatalogSeeder.seedSelectedStatesInBackground(
        services.db,
        services.index,
        normalized,
        (code) async {
          final upper = code.toUpperCase();
          if (upper == nationwideState) return services.loadState(upper);
          final file = files[upper];
          if (file != null && file.existsSync()) return file.readAsBytesSync();
          return services.loadState(upper);
        },
        versionOverride: resolvedManifest.version,
        onProgress: onSeedProgress,
      );
      for (final code in normalized) {
        final sha = resolvedManifest.states[code]?.sha256;
        if (sha != null && sha.isNotEmpty) {
          services.db.setMeta('state_sha_$code', sha);
        }
      }
    }
    loadedStates = services.db.loadedStates().toSet();
    packs = services.packManager.catalog();
    storage = services.packManager.storageBreakdown();
    await refresh();
    notifyListeners();
  }

  Future<void> installPack(String packId) async {
    var last = DateTime.fromMillisecondsSinceEpoch(0);
    await services.packManager.installPack(
      packId,
      downloadTiles: !strictOffline && !services.usePlaceholderTiles,
      onProgress: (_) {
        // Rebuilding the list of 3,000+ packs is not free, so pace it.
        final now = DateTime.now();
        if (now.difference(last).inMilliseconds < 400) return;
        last = now;
        packs = services.packManager.catalog();
        notifyListeners();
      },
    );
    loadedStates = services.db.loadedStates().toSet();
    packs = services.packManager.catalog();
    storage = services.packManager.storageBreakdown();
    await refresh();
  }

  void pausePack(String packId) {
    services.packManager.pause(packId);
    notifyListeners();
  }

  Future<void> deletePack(
    String packId, {
    bool preserveFavorites = false,
  }) async {
    await services.packManager.deletePack(
      packId,
      preserveFavorites: preserveFavorites,
    );
    loadedStates = services.db.loadedStates().toSet();
    if (packId.startsWith('state-')) {
      final removedState = packId.substring(6).toUpperCase();
      if (filter.stateCodes.contains(removedState)) {
        final nextStates = filter.stateCodes
            .where((s) => s != removedState)
            .toList();
        final nextCounties = filter.countyFipsList
            .where(
              (fips) => services.index.byFips[fips]?.stateCode != removedState,
            )
            .toList();
        filter = filter.copyWith(
          stateCodes: nextStates,
          clearState: nextStates.isEmpty,
          countyFipsList: nextCounties,
          clearCounty: nextCounties.isEmpty,
        );
      }
    }
    packs = services.packManager.catalog();
    storage = services.packManager.storageBreakdown();
    await refresh();
  }

  Future<int> importText(String text, {required String filename}) async {
    final lower = filename.toLowerCase();
    late final List<FrequencyRecord> records;
    if (lower.endsWith('.json')) {
      records = JsonImporter().parse(text);
    } else if (PresetImporter().looksLikeChirp(text)) {
      records = PresetImporter().parseChirpCsv(text);
    } else {
      records = CsvImporter().parse(text).records;
    }
    final inserted = services.db.insertFrequencies(records);
    await refresh();
    storage = services.packManager.storageBreakdown();
    notifyListeners();
    return inserted;
  }

  Future<int> importSqlite(String path) async {
    final records = SqliteImporter().parseFile(path);
    final inserted = services.db.insertFrequencies(records);
    await refresh();
    storage = services.packManager.storageBreakdown();
    notifyListeners();
    return inserted;
  }

  List<FrequencyRecord> recordsForPresetSource() {
    switch (presetSource) {
      case PresetSourceKind.favorites:
        return services.db.queryAll(
          filter.copyWith(favoritesOnly: true, origin: observer, limit: 5000),
        );
      case PresetSourceKind.receivable:
        return services.db.queryAll(
          filter.copyWith(receivableOnly: true, origin: observer, limit: 5000),
        );
      case PresetSourceKind.repeaters:
        return services.db.queryAll(
          filter.copyWith(repeatersOnly: true, origin: observer, limit: 5000),
        );
      case PresetSourceKind.state:
        return services.db.queryAll(
          filter.copyWith(origin: observer, limit: 5000),
        );
      case PresetSourceKind.county:
      case PresetSourceKind.currentFilter:
      case PresetSourceKind.mapSelection:
        return services.db.queryAll(
          filter.copyWith(origin: observer, limit: 5000),
        );
    }
  }

  GeneratedPreset generatePreset() {
    lastPreset = PresetGenerator().generate(
      records: recordsForPresetSource(),
      options: presetOptions,
      origin: observer,
      receiver: receiver,
      terrain: terrain,
    );
    notifyListeners();
    return lastPreset!;
  }

  Future<String> savePresetLocally() async {
    final preset = lastPreset ?? generatePreset();
    services.exportDir.createSync(recursive: true);
    final file = File(p.join(services.exportDir.path, preset.filename));
    await file.writeAsString(preset.contents);
    lastExportPath = file.path;
    storage = services.packManager.storageBreakdown();
    notifyListeners();
    return file.path;
  }

  void updatePresetOptions(PresetOptions options) {
    presetOptions = options;
    notifyListeners();
  }

  void updatePresetSource(PresetSourceKind source) {
    presetSource = source;
    notifyListeners();
  }

  CatalogUpdateService _buildUpdateService() => CatalogUpdateService(
    db: services.db,
    networkGate: services.networkGate,
    rootDir: services.rootDir,
    index: services.index,
    manifestUrl: services.downloader.manifestUrl,
    httpClient: services.downloader.httpClient,
    trustedPackOrigins: services.downloader.trustedPackOrigins,
    trustedRedirectHosts: services.downloader.trustedRedirectHosts,
    connectivityProbe: services.connectivityProbe,
    autoUpdateMode: autoUpdateMode,
    onManifest: (manifest) => services.downloader.lastManifest = manifest,
    onDbReopened: (path) {
      final reopened = AppDatabase.openFile(path);
      services.replaceDatabase(reopened);
      return reopened;
    },
  );

  /// Fetches manifest & returns pending update size without downloading packs.
  Future<PendingCatalogUpdate?> inspectCatalogUpdate() async {
    if (strictOffline) return null;
    try {
      return await _buildUpdateService().inspectUpdate();
    } catch (_) {
      return null;
    }
  }

  /// Catalog freshness check. No-ops when Strict Offline Mode is on, and in
  /// background mode respects [autoUpdateMode] + [services.connectivityProbe].
  Future<CatalogUpdateResult> checkCatalogUpdate({
    bool manual = false,
    CatalogManifest? prefetchedManifest,
  }) async {
    if (strictOffline) {
      final blocked = CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.blockedOffline,
        localVersion: services.db.getMeta('catalog_version'),
        message: 'Blocked by Strict Offline Mode',
      );
      lastCatalogUpdate = blocked;
      notifyListeners();
      return blocked;
    }
    catalogUpdateBusy = true;
    notifyListeners();
    final service = _buildUpdateService();
    final result = manual
        ? await service.checkAndApply(
            manual: true,
            prefetchedManifest: prefetchedManifest,
          )
        : await service.checkInBackground();
    lastCatalogUpdate = result;
    catalogUpdateBusy = false;
    if (result.didUpdate) {
      services.restoreUpdatedIndex();
      loadedStates = services.db.loadedStates().toSet();
      packs = services.packManager.catalog();
      storage = services.packManager.storageBreakdown();
      await refresh();
    }
    notifyListeners();
    return result;
  }
}
