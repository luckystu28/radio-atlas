enum ReceiverKind { handheldRubberDuck, mobileWhip, baseStation }

enum TerrainPreset { urban, suburban, rural, lineOfSight }

class ReceiverProfile {
  const ReceiverProfile({
    required this.kind,
    required this.label,
    required this.antennaGainDbi,
    required this.heightMeters,
    required this.sensitivityDbm,
    required this.cableLossDb,
    required this.txPowerWatts,
  });

  final ReceiverKind kind;
  final String label;
  final double antennaGainDbi;
  final double heightMeters;
  final double sensitivityDbm;
  final double cableLossDb;

  /// Typical user transmit power for two-way repeater talk-in estimation.
  final double txPowerWatts;

  static const handheld = ReceiverProfile(
    kind: ReceiverKind.handheldRubberDuck,
    label: 'Handheld rubber duck',
    antennaGainDbi: -2.0,
    heightMeters: 1.5,
    sensitivityDbm: -113.0,
    cableLossDb: 0.0,
    txPowerWatts: 5.0,
  );

  static const mobile = ReceiverProfile(
    kind: ReceiverKind.mobileWhip,
    label: 'Mobile whip',
    antennaGainDbi: 3.0,
    heightMeters: 2.0,
    sensitivityDbm: -116.0,
    cableLossDb: 1.0,
    txPowerWatts: 50.0,
  );

  static const base = ReceiverProfile(
    kind: ReceiverKind.baseStation,
    label: 'Base antenna',
    antennaGainDbi: 6.0,
    heightMeters: 10.0,
    sensitivityDbm: -119.0,
    cableLossDb: 2.0,
    txPowerWatts: 50.0,
  );

  static const all = [handheld, mobile, base];

  static ReceiverProfile byKind(ReceiverKind kind) {
    return all.firstWhere((profile) => profile.kind == kind);
  }
}

extension TerrainPresetX on TerrainPreset {
  String get label => switch (this) {
    TerrainPreset.urban => 'Urban',
    TerrainPreset.suburban => 'Suburban',
    TerrainPreset.rural => 'Rural',
    TerrainPreset.lineOfSight => 'Line-of-sight',
  };

  /// Relative building clutter adjustment above Egli's irregular-terrain baseline.
  /// Okumura-Hata already includes its own urban/suburban/rural environment terms.
  double get clutterLossDb => switch (this) {
    TerrainPreset.urban => 10.0,
    TerrainPreset.suburban => 4.0,
    TerrainPreset.rural => 0.0,
    TerrainPreset.lineOfSight => 0.0,
  };
}
