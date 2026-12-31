import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/core/geo/geo_math.dart';
import 'package:radio_atlas/core/rf/propagation.dart';
import 'package:radio_atlas/core/rf/receiver_profile.dart';
import 'package:radio_atlas/data/models/frequency_record.dart';

void main() {
  test('4/3-earth radio horizon grows with antenna height', () {
    final low = RfPropagation.radioHorizonKm(10, 1.5);
    final high = RfPropagation.radioHorizonKm(150, 1.5);
    expect(high, greaterThan(low));
    expect(high, closeTo(4.12 * (12.247 + 1.2247), 0.3));
  });

  test('free space path loss increases with distance and frequency', () {
    final near = RfPropagation.fsplDb(1, 146);
    final far = RfPropagation.fsplDb(10, 146);
    final uhf = RfPropagation.fsplDb(10, 446);
    expect(far, greaterThan(near));
    expect(uhf, greaterThan(far));
    expect(near, closeTo(32.44 + 20 * 2.16435, 0.2));
  });

  test(
    'Okumura-Hata suburban and rural corrections reduce loss below urban',
    () {
      final urban = RfPropagation.hataDb(
        freqMhz: 146.745,
        txHeightM: 100,
        rxHeightM: 2,
        distanceKm: 10,
        terrain: TerrainPreset.urban,
      );
      final suburban = RfPropagation.hataDb(
        freqMhz: 146.745,
        txHeightM: 100,
        rxHeightM: 2,
        distanceKm: 10,
        terrain: TerrainPreset.suburban,
      );
      final rural = RfPropagation.hataDb(
        freqMhz: 146.745,
        txHeightM: 100,
        rxHeightM: 2,
        distanceKm: 10,
        terrain: TerrainPreset.rural,
      );
      // Suburban correction at 146.745 MHz is -2*log10(146.745/28)^2 - 5.4 ~= -6.44 dB.
      expect(urban - suburban, closeTo(6.44, 0.2));
      expect(suburban, greaterThan(rural));
    },
  );

  test('metric Egli formula uses 87.96 dB constant (not imperial 117)', () {
    final loss = RfPropagation.egliDb(
      freqMhz: 100,
      txHeightM: 100,
      rxHeightM: 2,
      distanceKm: 10,
    );
    // 87.96 + 40*1 + 20*2 - 20*2 - 20*log10(2) = 127.96 - 6.02 = 121.94 dB.
    expect(loss, closeTo(121.94, 0.2));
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
    expect(
      handheld.fringeKm,
      lessThanOrEqualTo(handheld.radioHorizonKm + 0.01),
    );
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

  test(
    'KX3B Holtwood PA reaches Leola PA (~24 km) with mobile whip + suburban',
    () {
      final holtwood = const GeoPoint(39.880489, -76.268426);
      final leola = const GeoPoint(40.0868, -76.1847);
      final distKm = GeoMath.distanceKm(holtwood, leola);
      expect(distKm, closeTo(24.02, 0.2));

      const kx3b = FrequencyRecord(
        frequencyHz: 146745000,
        inputFrequencyHz: 146145000,
        offsetHz: -600000,
        mode: 'FM',
        tone: '114.8',
        callsign: 'KX3B',
        serviceType: 'Amateur/Ham',
        stateCode: 'PA',
        countyName: 'Lancaster County',
        countyFips: '42071',
        latitude: 39.880489,
        longitude: -76.268426,
        source: 'HearHam',
        notes: 'Repeater · Allstar',
      );

      expect(kx3b.effectiveErpWatts, RfDefaults.repeaterErpWatts);
      expect(kx3b.effectiveHaat, RfDefaults.repeaterHaatMeters);

      final mobile = RfPropagation.estimateRanges(
        frequencyHz: kx3b.frequencyHz,
        erpWatts: kx3b.effectiveErpWatts,
        haatMeters: kx3b.effectiveHaat,
        receiver: ReceiverProfile.mobile,
        terrain: TerrainPreset.suburban,
        isRepeater: true,
      );
      expect(mobile.reliableKm, greaterThanOrEqualTo(distKm));
      expect(mobile.fringeKm, greaterThanOrEqualTo(distKm));

      final handheld = RfPropagation.estimateRanges(
        frequencyHz: kx3b.frequencyHz,
        erpWatts: kx3b.effectiveErpWatts,
        haatMeters: kx3b.effectiveHaat,
        receiver: ReceiverProfile.handheld,
        terrain: TerrainPreset.suburban,
        isRepeater: true,
      );
      expect(handheld.fringeKm, greaterThan(20.0));
      expect(handheld.talkInLimited, isTrue);
    },
  );

  test('radii are monotonic with threshold, ERP, and HAAT', () {
    final lowErp = RfPropagation.estimateRanges(
      frequencyHz: 444500000,
      erpWatts: 10,
      haatMeters: 50,
      receiver: ReceiverProfile.mobile,
      terrain: TerrainPreset.suburban,
    );
    final highErp = RfPropagation.estimateRanges(
      frequencyHz: 444500000,
      erpWatts: 100,
      haatMeters: 50,
      receiver: ReceiverProfile.mobile,
      terrain: TerrainPreset.suburban,
    );
    final highHaat = RfPropagation.estimateRanges(
      frequencyHz: 444500000,
      erpWatts: 100,
      haatMeters: 150,
      receiver: ReceiverProfile.mobile,
      terrain: TerrainPreset.suburban,
    );

    for (final est in [lowErp, highErp, highHaat]) {
      expect(est.strongKm, lessThanOrEqualTo(est.reliableKm));
      expect(est.reliableKm, lessThanOrEqualTo(est.fringeKm));
      expect(est.fringeKm, lessThanOrEqualTo(est.radioHorizonKm + 0.01));
    }
    expect(highErp.reliableKm, greaterThan(lowErp.reliableKm));
    expect(highHaat.reliableKm, greaterThan(highErp.reliableKm));
  });

  test('talk-in cap limits 5 W handheld on a high-power repeater while mobile stays balanced', () {
    final htDownlinkOnly = RfPropagation.estimateRanges(
      frequencyHz: 146745000,
      erpWatts: 100,
      haatMeters: 100,
      receiver: ReceiverProfile.handheld,
      terrain: TerrainPreset.suburban,
      isRepeater: false,
    );
    final htTwoWay = RfPropagation.estimateRanges(
      frequencyHz: 146745000,
      erpWatts: 100,
      haatMeters: 100,
      receiver: ReceiverProfile.handheld,
      terrain: TerrainPreset.suburban,
      isRepeater: true,
    );
    expect(htTwoWay.talkInLimited, isTrue);
    expect(htTwoWay.reliableKm, lessThan(htDownlinkOnly.reliableKm));

    final mobileTwoWay = RfPropagation.estimateRanges(
      frequencyHz: 146745000,
      erpWatts: 50,
      haatMeters: 100,
      receiver: ReceiverProfile.mobile,
      terrain: TerrainPreset.suburban,
      isRepeater: true,
    );
    expect(mobileTwoWay.talkInLimited, isFalse);
  });

  test('FCC public safety and FM broadcast rows produce realistic ranges', () {
    // WPZA535: 855.2375 MHz Public Safety, 250 W ERP, 102 m HAAT
    final ps = RfPropagation.estimateRanges(
      frequencyHz: 855237500,
      erpWatts: 250,
      haatMeters: 102,
      receiver: ReceiverProfile.mobile,
      terrain: TerrainPreset.suburban,
    );
    expect(ps.reliableKm, inInclusiveRange(20, 48));
    expect(ps.fringeKm, inInclusiveRange(35, 50));

    // KDKA-FM: 93.7 MHz FM Broadcast, 41 kW ERP, 167 m HAAT
    final fm = RfPropagation.estimateRanges(
      frequencyHz: 93700000,
      erpWatts: 41000,
      haatMeters: 167,
      receiver: ReceiverProfile.mobile,
      terrain: TerrainPreset.suburban,
    );
    expect(fm.strongKm, greaterThan(45));
    expect(fm.fringeKm, closeTo(fm.radioHorizonKm, 1.0));
  });

  test('FrequencyRecord detects USGS 3DEP terrain-estimated HAAT tag', () {
    const withTag = FrequencyRecord(
      frequencyHz: 146745000,
      mode: 'FM',
      serviceType: 'Amateur/Ham',
      stateCode: 'PA',
      countyName: 'Lancaster County',
      countyFips: '42071',
      haatMeters: 112,
      notes: 'Repeater · Allstar · USGS 3DEP HAAT',
    );
    const withoutTag = FrequencyRecord(
      frequencyHz: 146745000,
      mode: 'FM',
      serviceType: 'Amateur/Ham',
      stateCode: 'PA',
      countyName: 'Lancaster County',
      countyFips: '42071',
      haatMeters: 112,
      notes: 'Repeater · Allstar',
    );
    expect(withTag.hasTerrainEstimatedHaat, isTrue);
    expect(withoutTag.hasTerrainEstimatedHaat, isFalse);
  });
}
