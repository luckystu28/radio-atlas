import '../../core/geo/geo_math.dart';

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
    this.bounds,
    this.favoritesOnly = false,
    this.receivableOnly = false,
    this.includeNationwide = true,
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
  final GeoBounds? bounds;
  final bool favoritesOnly;
  final bool receivableOnly;

  /// Adds nationwide channels (FRS, marine, interop) to state and county lists.
  final bool includeNationwide;
  final GeoPoint? origin;
  final double? maxDistanceKm;
  final int limit;
  final int offset;
  final int? afterId;
  final FrequencyOrder orderBy;

  FrequencyQuery copyWith({
    String? text,
    String? stateCode,
    String? countyFips,
    String? serviceType,
    String? mode,
    String? band,
    double? minHz,
    double? maxHz,
    GeoBounds? bounds,
    bool? favoritesOnly,
    bool? receivableOnly,
    bool? includeNationwide,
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
    bool clearText = false,
  }) {
    return FrequencyQuery(
      text: clearText ? null : (text ?? this.text),
      stateCode: clearState ? null : (stateCode ?? this.stateCode),
      countyFips: clearCounty ? null : (countyFips ?? this.countyFips),
      serviceType: clearService ? null : (serviceType ?? this.serviceType),
      mode: clearMode ? null : (mode ?? this.mode),
      band: clearBand ? null : (band ?? this.band),
      minHz: minHz ?? this.minHz,
      maxHz: maxHz ?? this.maxHz,
      bounds: bounds ?? this.bounds,
      favoritesOnly: favoritesOnly ?? this.favoritesOnly,
      receivableOnly: receivableOnly ?? this.receivableOnly,
      includeNationwide: includeNationwide ?? this.includeNationwide,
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
