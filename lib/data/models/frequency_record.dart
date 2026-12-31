class FrequencyRecord {
  const FrequencyRecord({
    this.id,
    required this.frequencyHz,
    this.inputFrequencyHz,
    this.offsetHz,
    required this.mode,
    this.tone,
    this.dpl,
    this.nac,
    this.colorCode,
    this.callsign,
    this.licensee,
    this.agency,
    required this.serviceType,
    required this.stateCode,
    required this.countyName,
    required this.countyFips,
    this.latitude,
    this.longitude,
    this.erpWatts,
    this.haatMeters,
    this.source,
    this.packId,
    this.notes,
    this.city,
    this.isFavorite = false,
  });

  final int? id;
  final double frequencyHz;
  final double? inputFrequencyHz;
  final double? offsetHz;
  final String mode;
  final String? tone;
  final String? dpl;
  final String? nac;
  final String? colorCode;
  final String? callsign;
  final String? licensee;
  final String? agency;
  final String serviceType;
  final String stateCode;
  final String countyName;
  final String countyFips;
  final double? latitude;
  final double? longitude;
  final double? erpWatts;
  final double? haatMeters;
  final String? source;
  final String? packId;
  final String? notes;
  final String? city;
  final bool isFavorite;

  /// True when [haatMeters] was computed from USGS 3DEP terrain elevation.
  bool get hasTerrainEstimatedHaat => (notes ?? '').contains('USGS 3DEP HAAT');

  bool get _hasDuplexOffset =>
      inputFrequencyHz != null && (inputFrequencyHz! - frequencyHz).abs() > 1;

  /// Duplex repeater: a listed input offset, or a HearHam row marked Repeater.
  bool get isDuplexRepeater {
    if (_hasDuplexOffset) return true;
    final n = (notes ?? '').toLowerCase();
    return source == 'HearHam' && !n.contains('node') && !n.contains('simplex');
  }

  /// HearHam simplex node (AllStar/EchoLink personal or club node, no offset).
  bool get isSimplexNode => source == 'HearHam' && !_hasDuplexOffset;

  /// Effective radiated power for the range model, falling back to documented
  /// repeater/node/generic defaults when catalog rows omit ERP.
  double get effectiveErpWatts {
    if (erpWatts != null) return erpWatts!;
    if (isDuplexRepeater) return 50.0;
    if (isSimplexNode) return 15.0;
    return 25.0;
  }

  /// Antenna height for the range model. Valley sites can have a negative
  /// HAAT, which the model can't use, so 10 m is the floor. Rows without a
  /// HAAT (older catalogs, or sites the terrain step could not compute) fall
  /// back to 100 m for duplex repeaters and 30 m otherwise.
  double get effectiveHaat {
    final fallback = isDuplexRepeater ? 100.0 : 30.0;
    final h = haatMeters ?? fallback;
    return h < 10 ? 10 : h;
  }

  double get frequencyMhz => frequencyHz / 1e6;

  String get displayName {
    if (callsign != null && callsign!.trim().isNotEmpty) return callsign!;
    if (agency != null && agency!.trim().isNotEmpty) return agency!;
    if (licensee != null && licensee!.trim().isNotEmpty) return licensee!;
    return '${frequencyMhz.toStringAsFixed(4)} $mode'; // keep simple display fallback
  }

  String get placeName => stateCode == 'US' ? 'Nationwide' : '$countyName, $stateCode';

  bool get hasLocation => latitude != null && longitude != null;

  bool get looksTrunked {
    final blob = '${notes ?? ''} ${agency ?? ''} $mode'.toLowerCase();
    return blob.contains('trunk') ||
        blob.contains('simulcast') ||
        (mode.toUpperCase() == 'P25' && frequencyHz >= 769e6);
  }

  bool get looksEncrypted {
    final blob = '${notes ?? ''} ${tone ?? ''}'.toLowerCase();
    return blob.contains('encrypt') || blob.contains(' aes') || blob.contains('des-ofb');
  }

  FrequencyRecord copyWith({
    int? id,
    bool? isFavorite,
    String? packId,
    String? source,
  }) {
    return FrequencyRecord(
      id: id ?? this.id,
      frequencyHz: frequencyHz,
      inputFrequencyHz: inputFrequencyHz,
      offsetHz: offsetHz,
      mode: mode,
      tone: tone,
      dpl: dpl,
      nac: nac,
      colorCode: colorCode,
      callsign: callsign,
      licensee: licensee,
      agency: agency,
      serviceType: serviceType,
      stateCode: stateCode,
      countyName: countyName,
      countyFips: countyFips,
      latitude: latitude,
      longitude: longitude,
      erpWatts: erpWatts,
      haatMeters: haatMeters,
      source: source ?? this.source,
      packId: packId ?? this.packId,
      notes: notes,
      city: city,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'frequency_hz': frequencyHz,
        'frequency_mhz': frequencyMhz,
        'input_frequency_hz': inputFrequencyHz,
        'offset_hz': offsetHz,
        'mode': mode,
        'tone': tone,
        'dpl': dpl,
        'nac': nac,
        'color_code': colorCode,
        'callsign': callsign,
        'licensee': licensee,
        'agency': agency,
        'service_type': serviceType,
        'state_code': stateCode,
        'county_name': countyName,
        'county_fips': countyFips,
        'latitude': latitude,
        'longitude': longitude,
        'erp_watts': erpWatts,
        'haat_meters': haatMeters,
        'source': source,
        'pack_id': packId,
        'notes': notes,
        'city': city,
        'is_favorite': isFavorite,
      };

  factory FrequencyRecord.fromJson(Map<String, dynamic> json) {
    double? asDouble(Object? value) {
      if (value == null || value == '') return null;
      if (value is num) return value.toDouble();
      return double.tryParse(value.toString());
    }

    final freqHz = asDouble(json['frequency_hz']) ??
        ((asDouble(json['frequency_mhz']) ?? 0) * 1e6);
    return FrequencyRecord(
      id: json['id'] is int ? json['id'] as int : int.tryParse('${json['id'] ?? ''}'),
      frequencyHz: freqHz,
      inputFrequencyHz: asDouble(json['input_frequency_hz']),
      offsetHz: asDouble(json['offset_hz']),
      mode: (json['mode'] ?? 'FM').toString(),
      tone: json['tone']?.toString(),
      dpl: json['dpl']?.toString(),
      nac: json['nac']?.toString(),
      colorCode: json['color_code']?.toString(),
      callsign: json['callsign']?.toString(),
      licensee: json['licensee']?.toString(),
      agency: json['agency']?.toString(),
      serviceType: (json['service_type'] ?? 'Business/Industrial').toString(),
      stateCode: (json['state_code'] ?? '').toString(),
      countyName: (json['county_name'] ?? '').toString(),
      countyFips: (json['county_fips'] ?? '').toString(),
      latitude: asDouble(json['latitude']),
      longitude: asDouble(json['longitude']),
      erpWatts: asDouble(json['erp_watts']),
      haatMeters: asDouble(json['haat_meters']),
      source: json['source']?.toString(),
      packId: json['pack_id']?.toString(),
      notes: json['notes']?.toString(),
      city: json['city']?.toString(),
      isFavorite: json['is_favorite'] == true || json['is_favorite'] == 1,
    );
  }

  factory FrequencyRecord.fromRow(Map row) {
    return FrequencyRecord.fromJson({
      for (final entry in row.entries) entry.key.toString(): entry.value,
    });
  }
}

class FrequencyBand {
  static String classify(double hz) {
    final mhz = hz / 1e6;
    if (mhz < 30) return 'HF';
    if (mhz < 88) return 'VHF Low';
    if (mhz < 108) return 'Broadcast FM';
    if (mhz < 137) return 'Aviation';
    if (mhz < 174) return 'VHF';
    if (mhz < 400) return 'UHF Low';
    if (mhz < 512) return 'UHF';
    if (mhz < 698) return 'UHF High';
    if (mhz < 806) return '700 MHz';
    if (mhz < 960) return '800 MHz';
    return 'Microwave';
  }

  static bool isVhf(double hz) {
    final mhz = hz / 1e6;
    return mhz >= 136 && mhz <= 174;
  }

  static bool isUhf(double hz) {
    final mhz = hz / 1e6;
    return mhz >= 400 && mhz <= 520;
  }

  static bool isDualBandHt(double hz) => isVhf(hz) || isUhf(hz);
}
