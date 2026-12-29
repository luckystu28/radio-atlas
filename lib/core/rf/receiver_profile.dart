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
  });

  final ReceiverKind kind;
  final String label;
  final double antennaGainDbi;
  final double heightMeters;
  final double sensitivityDbm;
  final double cableLossDb;

  static const handheld = ReceiverProfile(
    kind: ReceiverKind.handheldRubberDuck,
    label: 'Handheld rubber duck',
    antennaGainDbi: -2.0,
    heightMeters: 1.5,
    sensitivityDbm: -113.0,
    cableLossDb: 0.0,
  );

  static const mobile = ReceiverProfile(
    kind: ReceiverKind.mobileWhip,
    label: 'Mobile whip',
    antennaGainDbi: 3.0,
    heightMeters: 2.0,
    sensitivityDbm: -116.0,
    cableLossDb: 1.0,
  );

  static const base = ReceiverProfile(
    kind: ReceiverKind.baseStation,
    label: 'Base antenna',
    antennaGainDbi: 6.0,
    heightMeters: 10.0,
    sensitivityDbm: -119.0,
    cableLossDb: 2.0,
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

  double get clutterLossDb => switch (this) {
        TerrainPreset.urban => 18.0,
        TerrainPreset.suburban => 10.0,
        TerrainPreset.rural => 4.0,
        TerrainPreset.lineOfSight => 0.0,
      };
}
