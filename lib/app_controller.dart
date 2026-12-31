import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_services.dart';
import 'core/geo/geo_math.dart';
import 'core/theme/app_theme.dart';
import 'core/rf/propagation.dart';
import 'core/rf/receiver_profile.dart';
import 'data/importers/csv_importer.dart';
import 'data/importers/json_importer.dart';
import 'data/importers/sqlite_importer.dart';
import 'data/catalog/catalog_update_service.dart';
import 'data/db/app_database.dart';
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
      debugPersistenceInTests || !Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> init() async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      strictOffline = prefs.getBool('strict_offline') ?? false;
      mapStyle = MapStyle.byName(prefs.getString('map_style'));
      themeId = prefs.getString('theme_id') ?? AtlasThemeSpec.sunset.id;
      brightnessPreference = BrightnessPreference.byName(
        prefs.getString('brightness_pref'),
      );
      rememberLastView = prefs.getBool(rememberLastViewKey) ?? true;
    } catch (_) {
      strictOffline = false;
    }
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
    // Offline-first freshness: fire-and-forget; Strict Offline Mode no-ops.
    // ignore: unawaited_futures
    checkCatalogUpdate();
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
    filter = saved.filter;
    lastTab = saved.tab;
    receiver = ReceiverProfile.byKind(saved.receiver);
    terrain = saved.terrain;
    final center = saved.mapCenter;
    if (center != null) {
      mapCenter = center;
      mapZoom = saved.mapZoom!;
      mapCameraRegion = saved.mapCameraRegion ?? _regionKey;
    }
    exploreScroll = saved.exploreScroll;
  }

  String get _regionKey => '${filter.stateCode}|${filter.countyFips}';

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

  Future<void> refresh() async {
    loading = true;
    error = null;
    _countyCounts = null;
    notifyListeners();
    try {
      final result = services.db.query(
        filter.copyWith(origin: observer, limit: filter.limit, offset: 0),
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
      filter.copyWith(
        origin: observer,
        offset: page.length,
        limit: filter.limit,
      ),
    );
    page = [...page, ...result.items];
    notifyListeners();
  }

  void updateFilter(FrequencyQuery next) {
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
      erpWatts: record.erpWatts ?? 25,
      haatMeters: record.effectiveHaat,
      receiver: receiver,
      terrain: terrain,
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
      erpWatts: record.erpWatts ?? 25,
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

  StateRef? get selectedState => filter.stateCode == null
      ? null
      : services.states.where((s) => s.code == filter.stateCode).firstOrNull;

  CountyRef? get selectedCounty => services.index.byFips[filter.countyFips];

  String? stateOfCounty(String fips) => services.index.byFips[fips]?.stateCode;

  /// Map area for the chosen county or state, or null for the whole country.
  GeoBounds? get selectedBounds {
    final county = selectedCounty;
    if (county != null) return services.packManager.boundsFor(county.packId);
    final state = selectedState;
    return state == null ? null : services.packManager.boundsFor('state-${state.code}');
  }

  void setRegion({String? stateCode, String? countyFips}) {
    updateFilter(
      filter.copyWith(
        stateCode: stateCode,
        countyFips: countyFips,
        clearState: stateCode == null,
        clearCounty: countyFips == null,
      ),
    );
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

  Map<String, int> countyCounts() => _countyCounts ??= services.db.countsByCounty(filter);

  List<SiteGroup> sitesIn(GeoBounds view) {
    final sites = services.db.sites(view, filter.copyWith(includeNationwide: false));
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

  Future<void> installPack(String packId) async {
    var last = DateTime.fromMillisecondsSinceEpoch(0);
    await services.packManager.installPack(
      packId,
      downloadTiles: !strictOffline,
      onProgress: (_) {
        // Rebuilding the list of 3,000+ packs is not free, so pace it.
        final now = DateTime.now();
        if (now.difference(last).inMilliseconds < 400) return;
        last = now;
        packs = services.packManager.catalog();
        notifyListeners();
      },
    );
    packs = services.packManager.catalog();
    storage = services.packManager.storageBreakdown();
    await refresh();
  }

  void pausePack(String packId) {
    services.packManager.pause(packId);
    notifyListeners();
  }

  Future<void> deletePack(String packId) async {
    await services.packManager.deletePack(packId);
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
          filter.copyWith(
            receivableOnly: true,
            origin: observer,
            limit: 5000,
          ),
        );
      case PresetSourceKind.repeaters:
        return services.db.queryAll(
          filter.copyWith(
            repeatersOnly: true,
            origin: observer,
            limit: 5000,
          ),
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

  /// Background catalog freshness check. No-ops when Strict Offline Mode is on.
  Future<CatalogUpdateResult> checkCatalogUpdate({bool manual = false}) async {
    if (strictOffline) {
      final blocked = CatalogUpdateResult(
        outcome: CatalogUpdateOutcome.blockedOffline,
        localVersion: services.db.getMeta('catalog_version'),
        message: 'Strict Offline Mode',
      );
      lastCatalogUpdate = blocked;
      notifyListeners();
      return blocked;
    }
    catalogUpdateBusy = true;
    notifyListeners();
    final service = CatalogUpdateService(
      db: services.db,
      networkGate: services.networkGate,
      rootDir: services.rootDir,
      onDbReopened: (path) {
        final reopened = AppDatabase.openFile(path);
        services.replaceDatabase(reopened);
        return reopened;
      },
    );
    final result = await service.checkInBackground();
    lastCatalogUpdate = result;
    catalogUpdateBusy = false;
    if (result.didUpdate) {
      await refresh();
    }
    notifyListeners();
    return result;
  }

}
