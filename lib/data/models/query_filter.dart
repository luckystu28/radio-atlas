import '../../core/geo/geo_math.dart';

/// Filter for repeaters and PL/CTCSS/DCS tone presence.
enum RepeaterFilter {
  all('All channels'),
  repeatersOnly('Repeaters only'),
  repeatersWithTone('Repeaters with PL tone');

  const RepeaterFilter(this.label);
  final String label;
}

/// Quick frequency band picks (MHz) for the frequency range filter.
enum FrequencyBandPreset {
  hf('HF', '3–30 MHz', 3.0, 30.0),
  vhf('VHF', '30–300 MHz', 30.0, 300.0),
  uhf('UHF', '300–512 MHz', 300.0, 512.0),
  band700_800('700/800 MHz', '698–896 MHz', 698.0, 896.0);

  const FrequencyBandPreset(this.label, this.rangeLabel, this.minMhz, this.maxMhz);
  final String label;
  final String rangeLabel;
  final double minMhz;
  final double maxMhz;

  double get minHz => minMhz * 1e6;
  double get maxHz => maxMhz * 1e6;
}

/// Receiver / hardware profiles matched against catalog frequency, mode & service fields.
enum HardwareProfile {
  analogFmHandheld(
    'Analog FM Handheld',
    'Baofeng / VHF–UHF FM (136–174 & 400–520 MHz)',
  ),
  gmrsFrs(
    'GMRS / FRS',
    '462–467 MHz GMRS & FRS channels',
  ),
  marineVhf(
    'Marine VHF',
    '156–162 MHz Marine VHF FM',
  ),
  airbandAm(
    'Airband AM',
    '108–137 MHz Aviation AM',
  ),
  digitalP25Scanner(
    'Digital / P25 Scanner',
    'P25, DMR, NXDN, D-STAR, Fusion & TETRA',
  );

  const HardwareProfile(this.label, this.subtitle);
  final String label;
  final String subtitle;
}

/// Signal / modulation modes matched against real catalog mode, notes & tone fields.
enum SignalModeFilter {
  fm('FM'),
  am('AM'),
  dmr('DMR'),
  p25('P25'),
  dstar('D-STAR'),
  c4fmFusion('C4FM / Fusion'),
  nxdn('NXDN');

  const SignalModeFilter(this.label);
  final String label;
}

class FrequencyQuery {
  const FrequencyQuery({
    this.text,
    this.stateCode,
    this.countyFips,
    this.serviceType,
    this.mode,
    this.band,
    this.minHz,
    this.maxHz,
    this.hardwareProfile,
    this.signalMode,
    this.bounds,
    this.favoritesOnly = false,
    this.receivableOnly = false,
    this.includeNationwide = true,
    this.repeatersOnly = false,
    this.toneOnly = false,
    this.origin,
    this.maxDistanceKm,
    this.limit = 50,
    this.offset = 0,
    this.afterId,
    this.orderBy = FrequencyOrder.frequency,
  });

  final String? text;
  final String? stateCode;
  final String? countyFips;
  final String? serviceType;
  final String? mode;
  final String? band;
  final double? minHz;
  final double? maxHz;
  final HardwareProfile? hardwareProfile;
  final SignalModeFilter? signalMode;
  final GeoBounds? bounds;
  final bool favoritesOnly;
  final bool receivableOnly;

  /// Adds nationwide channels (FRS, marine, interop) to state and county lists.
  final bool includeNationwide;

  /// Only repeaters: HearHam repeaters and nodes, plus channels whose notes
  /// say repeater or that have a separate input frequency.
  final bool repeatersOnly;

  /// Only channels with a stored PL/CTCSS or DCS tone.
  final bool toneOnly;
  final GeoPoint? origin;
  final double? maxDistanceKm;
  final int limit;
  final int offset;
  final int? afterId;
  final FrequencyOrder orderBy;

  RepeaterFilter get repeaterFilter {
    if (!repeatersOnly) return RepeaterFilter.all;
    return toneOnly
        ? RepeaterFilter.repeatersWithTone
        : RepeaterFilter.repeatersOnly;
  }

  bool get hasFrequencyRange =>
      minHz != null || maxHz != null || (band != null && band!.isNotEmpty);

  /// Number of active filter controls shown on the filter bar badge.
  int get activeFilterCount {
    var count = 0;
    if (serviceType != null && serviceType!.isNotEmpty) count++;
    if (repeatersOnly) count++;
    if (hasFrequencyRange) count++;
    if (hardwareProfile != null) count++;
    if (signalMode != null) count++;
    if (favoritesOnly) count++;
    if (receivableOnly) count++;
    return count;
  }

  /// Clears all dropdown & toggle filters while preserving region and search text.
  FrequencyQuery resetFilters() => copyWith(
        clearService: true,
        clearMode: true,
        clearBand: true,
        clearMinHz: true,
        clearMaxHz: true,
        clearHardwareProfile: true,
        clearSignalMode: true,
        favoritesOnly: false,
        receivableOnly: false,
        repeatersOnly: false,
        toneOnly: false,
      );

  FrequencyQuery withRepeaterFilter(RepeaterFilter next) => switch (next) {
        RepeaterFilter.all => copyWith(repeatersOnly: false, toneOnly: false),
        RepeaterFilter.repeatersOnly =>
          copyWith(repeatersOnly: true, toneOnly: false),
        RepeaterFilter.repeatersWithTone =>
          copyWith(repeatersOnly: true, toneOnly: true),
      };

  FrequencyQuery copyWith({
    String? text,
    String? stateCode,
    String? countyFips,
    String? serviceType,
    String? mode,
    String? band,
    double? minHz,
    double? maxHz,
    HardwareProfile? hardwareProfile,
    SignalModeFilter? signalMode,
    GeoBounds? bounds,
    bool? favoritesOnly,
    bool? receivableOnly,
    bool? includeNationwide,
    bool? repeatersOnly,
    bool? toneOnly,
    GeoPoint? origin,
    double? maxDistanceKm,
    int? limit,
    int? offset,
    int? afterId,
    FrequencyOrder? orderBy,
    bool clearState = false,
    bool clearCounty = false,
    bool clearService = false,
    bool clearMode = false,
    bool clearBand = false,
    bool clearMinHz = false,
    bool clearMaxHz = false,
    bool clearHardwareProfile = false,
    bool clearSignalMode = false,
    bool clearText = false,
  }) {
    return FrequencyQuery(
      text: clearText ? null : (text ?? this.text),
      stateCode: clearState ? null : (stateCode ?? this.stateCode),
      countyFips: clearCounty ? null : (countyFips ?? this.countyFips),
      serviceType: clearService ? null : (serviceType ?? this.serviceType),
      mode: clearMode ? null : (mode ?? this.mode),
      band: clearBand ? null : (band ?? this.band),
      minHz: clearMinHz ? null : (minHz ?? this.minHz),
      maxHz: clearMaxHz ? null : (maxHz ?? this.maxHz),
      hardwareProfile: clearHardwareProfile
          ? null
          : (hardwareProfile ?? this.hardwareProfile),
      signalMode: clearSignalMode ? null : (signalMode ?? this.signalMode),
      bounds: bounds ?? this.bounds,
      favoritesOnly: favoritesOnly ?? this.favoritesOnly,
      receivableOnly: receivableOnly ?? this.receivableOnly,
      includeNationwide: includeNationwide ?? this.includeNationwide,
      repeatersOnly: repeatersOnly ?? this.repeatersOnly,
      toneOnly: toneOnly ?? this.toneOnly,
      origin: origin ?? this.origin,
      maxDistanceKm: maxDistanceKm ?? this.maxDistanceKm,
      limit: limit ?? this.limit,
      offset: offset ?? this.offset,
      afterId: afterId ?? this.afterId,
      orderBy: orderBy ?? this.orderBy,
    );
  }
}

enum FrequencyOrder { frequency, distance, service, name }

class PageResult<T> {
  const PageResult({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
  });

  final List<T> items;
  final int total;
  final int limit;
  final int offset;

  bool get hasMore => offset + items.length < total;
}
