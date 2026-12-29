import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/core/rf/propagation.dart';
import 'package:radio_atlas/core/rf/receiver_profile.dart';

void main() {
  test('radio horizon grows with antenna height', () {
    final low = RfPropagation.radioHorizonKm(10, 1.5);
    final high = RfPropagation.radioHorizonKm(150, 1.5);
    expect(high, greaterThan(low));
    expect(low, greaterThan(10));
  });

  test('free-space path loss increases with distance and frequency', () {
    final near = RfPropagation.fsplDb(1, 146);
    final far = RfPropagation.fsplDb(10, 146);
    final uhf = RfPropagation.fsplDb(10, 446);
    expect(far, greaterThan(near));
    expect(uhf, greaterThan(far));
    expect(near, closeTo(32.44 + 20 * 2.16435, 0.2));
  });

  test('handheld fringe range is shorter than base station range', () {
    final handheld = RfPropagation.estimateRanges(
      frequencyHz: 146940000,
      erpWatts: 50,
      haatMeters: 180,
      receiver: ReceiverProfile.handheld,
      terrain: TerrainPreset.suburban,
    );
    final base = RfPropagation.estimateRanges(
      frequencyHz: 146940000,
      erpWatts: 50,
      haatMeters: 180,
      receiver: ReceiverProfile.base,
      terrain: TerrainPreset.suburban,
    );
    expect(handheld.fringeKm, greaterThan(handheld.reliableKm));
    expect(handheld.reliableKm, greaterThan(handheld.strongKm));
    expect(base.fringeKm, greaterThan(handheld.fringeKm));
    expect(handheld.fringeKm, lessThanOrEqualTo(handheld.radioHorizonKm + 0.01));
  });

  test('urban clutter shrinks estimated range versus line of sight', () {
    final urban = RfPropagation.estimateRanges(
      frequencyHz: 155000000,
      erpWatts: 75,
      haatMeters: 45,
      receiver: ReceiverProfile.handheld,
      terrain: TerrainPreset.urban,
    );
    final los = RfPropagation.estimateRanges(
      frequencyHz: 155000000,
      erpWatts: 75,
      haatMeters: 45,
      receiver: ReceiverProfile.handheld,
      terrain: TerrainPreset.lineOfSight,
    );
    expect(los.reliableKm, greaterThan(urban.reliableKm));
    final urbanPower = RfPropagation.receivedPowerDbm(
      distanceKm: 10,
      frequencyHz: 155000000,
      erpWatts: 75,
      haatMeters: 45,
      receiver: ReceiverProfile.handheld,
      terrain: TerrainPreset.urban,
    );
    final losPower = RfPropagation.receivedPowerDbm(
      distanceKm: 10,
      frequencyHz: 155000000,
      erpWatts: 75,
      haatMeters: 45,
      receiver: ReceiverProfile.handheld,
      terrain: TerrainPreset.lineOfSight,
    );
    expect(losPower, greaterThan(urbanPower));
  });
}
