enum PackStatus { available, queued, downloading, paused, installed, error }

class PackInfo {
  const PackInfo({
    required this.packId,
    required this.stateCode,
    required this.stateName,
    this.countyFips,
    this.countyName,
    required this.version,
    this.recordCount = 0,
    this.estimatedBytes = 0,
    this.actualBytes = 0,
    this.tileBytes = 0,
    this.status = PackStatus.available,
    this.progress = 0,
    this.updatedAt,
    this.error,
    this.bundled = false,
  });

  final String packId;
  final String stateCode;
  final String stateName;
  final String? countyFips;
  final String? countyName;
  final String version;
  final int recordCount;
  final int estimatedBytes;
  final int actualBytes;
  final int tileBytes;
  final PackStatus status;
  final double progress;
  final DateTime? updatedAt;
  final String? error;
  final bool bundled;

  bool get isCounty => countyFips != null && countyFips!.isNotEmpty;
  String get title => countyName ?? stateName;

  PackInfo copyWith({
    int? recordCount,
    int? estimatedBytes,
    int? actualBytes,
    int? tileBytes,
    PackStatus? status,
    double? progress,
    DateTime? updatedAt,
    String? error,
    String? version,
  }) {
    return PackInfo(
      packId: packId,
      stateCode: stateCode,
      stateName: stateName,
      countyFips: countyFips,
      countyName: countyName,
      version: version ?? this.version,
      recordCount: recordCount ?? this.recordCount,
      estimatedBytes: estimatedBytes ?? this.estimatedBytes,
      actualBytes: actualBytes ?? this.actualBytes,
      tileBytes: tileBytes ?? this.tileBytes,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      updatedAt: updatedAt ?? this.updatedAt,
      error: error,
      bundled: bundled,
    );
  }
}

class StorageBreakdown {
  const StorageBreakdown({
    required this.databaseBytes,
    required this.packBytes,
    required this.tileBytes,
    required this.exportBytes,
    required this.frequencyCount,
    required this.installedPacks,
  });

  final int databaseBytes;
  final int packBytes;
  final int tileBytes;
  final int exportBytes;
  final int frequencyCount;
  final int installedPacks;

  int get totalBytes => databaseBytes + packBytes + tileBytes + exportBytes;
}

class CountyRef {
  const CountyRef({
    required this.stateCode,
    required this.countyFips,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.minLat,
    required this.maxLat,
    required this.minLon,
    required this.maxLon,
    required this.packId,
    this.recordCount = 0,
  });

  final String stateCode;
  final String countyFips;
  final String name;
  final int recordCount;
  final double latitude;
  final double longitude;
  final double minLat;
  final double maxLat;
  final double minLon;
  final double maxLon;
  final String packId;
}

class StateRef {
  const StateRef({
    required this.code,
    required this.name,
    required this.fips,
    required this.recordCount,
    this.downloadBytes = 0,
  });

  final String code;
  final String name;
  final String fips;
  final int recordCount;
  final int downloadBytes;
}
