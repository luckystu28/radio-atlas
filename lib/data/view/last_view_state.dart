import 'dart:convert';

import '../../app_controller.dart';
import '../../core/geo/geo_math.dart';
import '../../core/rf/receiver_profile.dart';
import '../models/query_filter.dart';

/// Versioned, on-device snapshot of the last view and filters.
///
/// Version 2 stores multi-value selections as lists so later multi-select
/// filters use the same payload. Version 1 (single values) is migrated on read.
class LastViewState {
  const LastViewState({
    this.tab = 0,
    this.filter = const FrequencyQuery(limit: 40),
    this.stateCodes = const [],
    this.countyFips = const [],
    this.serviceTypes = const [],
    this.hardwareProfiles = const [],
    this.signalModes = const [],
    this.bands = const [],
    this.mapLatitude,
    this.mapLongitude,
    this.mapZoom,
    this.mapCameraRegion,
    this.receiver = ReceiverKind.handheldRubberDuck,
    this.terrain = TerrainPreset.suburban,
    this.exploreScroll,
  });

  static const int currentSchemaVersion = 2;
  static const List<String> tabNames = [
    'explore',
    'map',
    'presets',
    'offline',
    'settings',
  ];

  final int tab;
  final FrequencyQuery filter;

  /// Multi-select sets. In the single-select app these hold at most one value.
  final List<String> stateCodes;
  final List<String> countyFips;
  final List<String> serviceTypes;
  final List<String> hardwareProfiles;
  final List<String> signalModes;
  final List<String> bands;

  final double? mapLatitude;
  final double? mapLongitude;
  final double? mapZoom;
  final String? mapCameraRegion;
  final ReceiverKind receiver;
  final TerrainPreset terrain;
  final double? exploreScroll;

  bool get hasMapCamera =>
      mapLatitude != null && mapLongitude != null && mapZoom != null;

  static LastViewState capture(AppController c) {
    final f = c.filter;
    return LastViewState(
      tab: c.lastTab,
      filter: f,
      stateCodes: [
        if (f.stateCode != null && f.stateCode!.isNotEmpty) f.stateCode!,
      ],
      countyFips: [
        if (f.countyFips != null && f.countyFips!.isNotEmpty) f.countyFips!,
      ],
      serviceTypes: [
        if (f.serviceType != null && f.serviceType!.isNotEmpty) f.serviceType!,
      ],
      hardwareProfiles: [
        if (f.hardwareProfile != null) f.hardwareProfile!.name,
      ],
      signalModes: [if (f.signalMode != null) f.signalMode!.name],
      bands: [if (f.band != null && f.band!.isNotEmpty) f.band!],
      mapLatitude: c.mapCenter?.latitude,
      mapLongitude: c.mapCenter?.longitude,
      mapZoom: c.mapCenter == null ? null : c.mapZoom,
      mapCameraRegion: c.mapCameraRegion,
      receiver: c.receiver.kind,
      terrain: c.terrain,
      exploreScroll: c.exploreScroll,
    );
  }

  String encode() => jsonEncode({
    'schemaVersion': currentSchemaVersion,
    'tab': tabNames[tab.clamp(0, tabNames.length - 1)],
    'search': filter.text ?? '',
    'filter': {
      'stateCodes': stateCodes,
      'countyFips': countyFips,
      'serviceTypes': serviceTypes,
      'hardwareProfiles': hardwareProfiles,
      'signalModes': signalModes,
      'bands': bands,
      'minHz': filter.minHz,
      'maxHz': filter.maxHz,
      'repeatersOnly': filter.repeatersOnly,
      'toneOnly': filter.toneOnly,
      'favoritesOnly': filter.favoritesOnly,
      'receivableOnly': filter.receivableOnly,
      'includeNationwide': filter.includeNationwide,
    },
    'map': {
      'latitude': mapLatitude,
      'longitude': mapLongitude,
      'zoom': mapZoom,
      'cameraRegion': mapCameraRegion,
      'receiver': receiver.name,
      'terrain': terrain.name,
    },
    'exploreScroll': exploreScroll,
  });

  /// Decodes a saved payload. Returns null when it is unreadable or from an
  /// unknown (newer) version; invalid fields fall back to defaults one by one.
  /// [stateExists] and [countyState] validate saved regions against the catalog.
  static LastViewState? decode(
    String? raw, {
    required bool Function(String code) stateExists,
    required String? Function(String fips) countyState,
  }) {
    if (raw == null || raw.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final root = decoded.cast<String, Object?>();
    final version = root['schemaVersion'];
    if (version is! int || version < 1 || version > currentSchemaVersion) {
      return null;
    }

    final filterJson = root['filter'] is Map
        ? (root['filter'] as Map).cast<String, Object?>()
        : <String, Object?>{};
    // Version 1 kept single values at the root or inside "filter".
    Object? field(String key) =>
        filterJson.containsKey(key) ? filterJson[key] : root[key];

    List<String> strings(String plural, String singular) {
      final value = field(plural);
      final out = <String>[];
      if (value is List) {
        for (final item in value) {
          if (item is String && item.isNotEmpty && !out.contains(item)) {
            out.add(item);
          }
        }
      } else {
        final single = field(singular);
        if (single is String && single.isNotEmpty) out.add(single);
      }
      return out;
    }

    var states = strings('stateCodes', 'stateCode').where(stateExists).toList();
    var counties = strings('countyFips', 'countyFips');
    counties = counties.where((fips) {
      final state = countyState(fips);
      if (state == null) return false;
      return states.isEmpty || states.contains(state);
    }).toList();
    // A county saved without its state implies that state.
    if (states.isEmpty && counties.isNotEmpty) {
      final state = countyState(counties.first);
      if (state != null && stateExists(state)) states = [state];
    }

    final services = strings('serviceTypes', 'serviceType');
    final hardware = strings(
      'hardwareProfiles',
      'hardwareProfile',
    ).where((n) => HardwareProfile.values.any((h) => h.name == n)).toList();
    final signals = strings(
      'signalModes',
      'signalMode',
    ).where((n) => SignalModeFilter.values.any((s) => s.name == n)).toList();
    final bands = strings('bands', 'band');

    double? hz(Object? v) {
      if (v is! num) return null;
      final d = v.toDouble();
      return d.isFinite && d >= 0 ? d : null;
    }

    bool flag(String key, bool fallback) {
      final v = field(key);
      return v is bool ? v : fallback;
    }

    final search = root['search'] ?? field('text');
    final text = search is String && search.trim().isNotEmpty ? search : null;

    final filter = FrequencyQuery(
      limit: 40,
      text: text,
      stateCode: states.isEmpty ? null : states.first,
      countyFips: counties.isEmpty ? null : counties.first,
      serviceType: services.isEmpty ? null : services.first,
      hardwareProfile: hardware.isEmpty
          ? null
          : HardwareProfile.values.byName(hardware.first),
      signalMode: signals.isEmpty
          ? null
          : SignalModeFilter.values.byName(signals.first),
      band: bands.isEmpty ? null : bands.first,
      minHz: hz(field('minHz')),
      maxHz: hz(field('maxHz')),
      repeatersOnly: flag('repeatersOnly', false),
      toneOnly: flag('toneOnly', false),
      favoritesOnly: flag('favoritesOnly', false),
      receivableOnly: flag('receivableOnly', false),
      includeNationwide: flag('includeNationwide', true),
    );

    var tab = 0;
    final tabValue = root['tab'];
    if (tabValue is String) {
      final i = tabNames.indexOf(tabValue);
      if (i >= 0) tab = i;
    } else if (tabValue is int && tabValue >= 0 && tabValue < tabNames.length) {
      tab = tabValue;
    }

    final map = root['map'] is Map
        ? (root['map'] as Map).cast<String, Object?>()
        : <String, Object?>{};
    double? num_(Object? v) =>
        v is num && v.toDouble().isFinite ? v.toDouble() : null;
    var lat = num_(map['latitude']);
    var lon = num_(map['longitude']);
    var zoom = num_(map['zoom']);
    if (lat == null ||
        lon == null ||
        zoom == null ||
        lat < -90 ||
        lat > 90 ||
        lon < -180 ||
        lon > 180 ||
        zoom < 3 ||
        zoom > 18) {
      lat = null;
      lon = null;
      zoom = null;
    }
    final receiverName = map['receiver'];
    final terrainName = map['terrain'];
    final scroll = num_(root['exploreScroll']);

    return LastViewState(
      tab: tab,
      filter: filter,
      stateCodes: states,
      countyFips: counties,
      serviceTypes: services,
      hardwareProfiles: hardware,
      signalModes: signals,
      bands: bands,
      mapLatitude: lat,
      mapLongitude: lon,
      mapZoom: zoom,
      mapCameraRegion: map['cameraRegion'] is String
          ? map['cameraRegion'] as String
          : null,
      receiver:
          ReceiverKind.values
              .where((k) => k.name == receiverName)
              .firstOrNull ??
          ReceiverKind.handheldRubberDuck,
      terrain:
          TerrainPreset.values
              .where((t) => t.name == terrainName)
              .firstOrNull ??
          TerrainPreset.suburban,
      exploreScroll: scroll != null && scroll >= 0 ? scroll : null,
    );
  }

  GeoPoint? get mapCenter =>
      hasMapCamera ? GeoPoint(mapLatitude!, mapLongitude!) : null;
}
