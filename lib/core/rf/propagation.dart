import 'dart:math' as math;

import 'receiver_profile.dart';

enum ReceptionClass { strong, reliable, fringe, none }

/// Documented fallback transmitter parameters when a catalog row has no ERP or HAAT.
///
/// Sources:
/// - Amateur VHF/UHF repeaters (2 m / 70 cm): ARRL Repeater Directory and US
///   regional frequency coordinators (ARCC, SERA, TASMA) typically coordinate
///   wide-area repeaters at 50-100 W ERP (e.g. 25-50 W PA into a 3-6 dBd
///   collinear minus ~2-3 dB duplexer/feedline loss) and 80-150 m HAAT on
///   elevated ridge/tower sites. We use conservative defaults of 50 W ERP and
///   100 m HAAT when transmitter data is missing.
/// - Simplex nodes (AllStar/EchoLink personal nodes without duplex offset):
///   15 W ERP and 30 m HAAT.
/// - Non-repeater rows missing ERP/HAAT (e.g. aviation, NOAA, unpopulated FCC):
///   25 W ERP and 30 m HAAT.
class RfDefaults {
  static const double repeaterErpWatts = 50.0;
  static const double repeaterHaatMeters = 100.0;

  static const double simplexNodeErpWatts = 15.0;
  static const double simplexNodeHaatMeters = 30.0;

  static const double genericErpWatts = 25.0;
  static const double genericHaatMeters = 30.0;

  /// Typical repeater receive-side net antenna gain (6 dBi collinear minus
  /// ~2 dB duplexer/feedline loss) and FM receiver 12 dB SINAD sensitivity
  /// (~0.25 uV into 50 ohms = -119 dBm).
  static const double repeaterRxNetGainDbi = 4.0;
  static const double repeaterRxSensitivityDbm = -119.0;
}

class RangeEstimate {
  const RangeEstimate({
    required this.strongKm,
    required this.reliableKm,
    required this.fringeKm,
    required this.radioHorizonKm,
    required this.model,
    this.isRepeater = false,
    this.talkInLimited = false,
    this.talkOutFringeKm,
    this.usedDefaultErp = false,
    this.usedDefaultHaat = false,
    this.terrainEstimatedHaat = false,
  });

  final double strongKm;
  final double reliableKm;
  final double fringeKm;
  final double radioHorizonKm;
  final String model;
  final bool isRepeater;
  final bool talkInLimited;
  final double? talkOutFringeKm;
  final bool usedDefaultErp;
  final bool usedDefaultHaat;
  final bool terrainEstimatedHaat;
}

class LinkBudget {
  const LinkBudget({
    required this.distanceKm,
    required this.bearingDeg,
    required this.pathLossDb,
    required this.receivedPowerDbm,
    required this.reception,
    required this.withinHorizon,
  });

  final double distanceKm;
  final double bearingDeg;
  final double pathLossDb;
  final double receivedPowerDbm;
  final ReceptionClass reception;
  final bool withinHorizon;
}

/// RF helpers: 4/3-earth radio horizon, FSPL, Okumura-Hata, and metric Egli.
class RfPropagation {
  /// Egli-to-Hata blend band below 130 MHz.
  static const double blendLowStartMhz = 100;

  /// Hata-to-Egli blend band above 1500 MHz.
  static const double blendHighEndMhz = 1700;

  /// Conversion from ERP (relative to half-wave dipole, dBd) to EIRP (dBi).
  static const double erpToEirpDb = 2.15;

  /// Standard 4/3-earth radio horizon (k = 4/3 atmospheric refraction).
  static double radioHorizonKm(double txHeightM, double rxHeightM) {
    final ht = math.max(txHeightM, 1.0);
    final hr = math.max(rxHeightM, 1.0);
    return 4.12 * (math.sqrt(ht) + math.sqrt(hr));
  }

  static double fsplDb(double distanceKm, double freqMhz) {
    final d = math.max(distanceKm, 0.01);
    final f = math.max(freqMhz, 0.1);
    return 20 * _log10(d) + 20 * _log10(f) + 32.44;
  }

  /// Okumura-Hata (1980) median path loss between isotropic antennas.
  /// Nominal validity: 150-1500 MHz (smoothly extended down to 130 MHz to cover
  /// the 2 m amateur band without a discontinuity), hb 30-200 m, hm 1-10 m.
  static double hataDb({
    required double freqMhz,
    required double txHeightM,
    required double rxHeightM,
    required double distanceKm,
    required TerrainPreset terrain,
  }) {
    final f = freqMhz.clamp(130.0, 1500.0);
    final hb = txHeightM.clamp(30.0, 200.0);
    final hm = rxHeightM.clamp(1.0, 10.0);
    final d = math.max(distanceKm, 0.1);
    final aHm = (1.1 * _log10(f) - 0.7) * hm - (1.56 * _log10(f) - 0.8);
    var loss =
        69.55 +
        26.16 * _log10(f) -
        13.82 * _log10(hb) -
        aHm +
        (44.9 - 6.55 * _log10(hb)) * _log10(d);
    if (terrain == TerrainPreset.suburban) {
      loss = loss - 2 * math.pow(_log10(f / 28.0), 2) - 5.4;
    } else if (terrain == TerrainPreset.rural ||
        terrain == TerrainPreset.lineOfSight) {
      loss = loss - 4.78 * math.pow(_log10(f), 2) + 18.33 * _log10(f) - 40.94;
    }
    return loss;
  }

  /// Metric isotropic Egli (1957) median irregular-terrain path loss.
  /// Derived from plane-earth loss (120 + 40 log10(d_km) - 20 log10(ht*hr))
  /// plus Egli's 40 MHz frequency factor (20 log10(f_MHz / 40) = 20 log10(f) - 32.04):
  /// constant = 120 - 32.04 = 87.96 dB.
  static double egliDb({
    required double freqMhz,
    required double txHeightM,
    required double rxHeightM,
    required double distanceKm,
  }) {
    final d = math.max(distanceKm, 0.1);
    final hb = math.max(txHeightM, 1.0);
    final hm = math.max(rxHeightM, 1.0);
    return 87.96 +
        40 * _log10(d) +
        20 * _log10(math.max(freqMhz, 0.1)) -
        20 * _log10(hb) -
        20 * _log10(hm);
  }

  static double pathLossDb({
    required double distanceKm,
    required double freqMhz,
    required double txHeightM,
    required double rxHeightM,
    required TerrainPreset terrain,
  }) {
    final fspl = fsplDb(distanceKm, freqMhz);
    if (terrain == TerrainPreset.lineOfSight) {
      return fspl;
    }
    double hataLoss() => math.max(
      fspl,
      hataDb(
        freqMhz: freqMhz,
        txHeightM: txHeightM,
        rxHeightM: rxHeightM,
        distanceKm: distanceKm,
        terrain: terrain,
      ),
    );
    // Egli is an irregular-terrain median; add a modest clutter allowance.
    double egliLoss() => math.max(
      fspl,
      egliDb(
            freqMhz: freqMhz,
            txHeightM: txHeightM,
            rxHeightM: rxHeightM,
            distanceKm: distanceKm,
          ) +
          terrain.clutterLossDb,
    );

    // Okumura-Hata already embeds urban/suburban/rural clutter. It is used
    // from 130 to 1500 MHz. Outside that, Egli is used, with a blend across
    // 100-130 MHz and 1500-1700 MHz so neighbouring frequencies (for example
    // FM broadcast next to aviation and 2 m) do not jump between models.
    final double baseLoss;
    if (freqMhz >= 130 && freqMhz <= 1500) {
      baseLoss = hataLoss();
    } else if (freqMhz > blendLowStartMhz && freqMhz < 130) {
      final w = (freqMhz - blendLowStartMhz) / (130 - blendLowStartMhz);
      baseLoss = egliLoss() * (1 - w) + hataLoss() * w;
    } else if (freqMhz > 1500 && freqMhz < blendHighEndMhz) {
      final w = (freqMhz - 1500) / (blendHighEndMhz - 1500);
      baseLoss = hataLoss() * (1 - w) + egliLoss() * w;
    } else {
      baseLoss = egliLoss();
    }

    // Smooth spherical-earth diffraction taper approaching/beyond the 4/3-earth
    // radio horizon (~6 dB grazing loss at the horizon, 0 dB inside 85% horizon).
    final horizon = radioHorizonKm(txHeightM, rxHeightM);
    if (distanceKm > horizon * 0.85) {
      final excessRatio = (distanceKm - horizon * 0.85) / (horizon * 0.15);
      return baseLoss + 6.0 * excessRatio * excessRatio;
    }
    return baseLoss;
  }

  static double erpDbm(double erpWatts) {
    final watts = math.max(erpWatts, 0.001);
    return 10 * _log10(watts) + 30.0;
  }

  static double eirpDbmFromErp(double erpWatts) =>
      erpDbm(erpWatts) + erpToEirpDb;

  static RangeEstimate estimateRanges({
    required double frequencyHz,
    required double erpWatts,
    required double haatMeters,
    required ReceiverProfile receiver,
    required TerrainPreset terrain,
    bool isRepeater = false,
    bool usedDefaultErp = false,
    bool usedDefaultHaat = false,
    bool terrainEstimatedHaat = false,
  }) {
    final freqMhz = frequencyHz / 1e6;
    final txHeight = math.max(haatMeters, 3.0);
    final horizon = radioHorizonKm(txHeight, receiver.heightMeters);
    final model = terrain == TerrainPreset.lineOfSight
        ? 'FSPL + 4/3-earth horizon'
        : (freqMhz >= 130 && freqMhz <= 1500
              ? 'Okumura-Hata (${terrain.label.toLowerCase()})'
              : 'Egli (${terrain.label.toLowerCase()})');

    double radiusForBudget(double linkPowerDbm, double thresholdDbm) {
      var lo = 0.05;
      var hi = math.max(horizon * 1.25, 1.0);
      for (var i = 0; i < 30; i++) {
        final mid = (lo + hi) / 2;
        final pr =
            linkPowerDbm -
            pathLossDb(
              distanceKm: mid,
              freqMhz: freqMhz,
              txHeightM: txHeight,
              rxHeightM: receiver.heightMeters,
              terrain: terrain,
            );
        if (pr >= thresholdDbm) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      return math.min(lo, horizon);
    }

    // Downlink (talk-out): transmitter EIRP + receiver net antenna gain.
    final downlinkBudgetDbm =
        eirpDbmFromErp(erpWatts) +
        receiver.antennaGainDbi -
        receiver.cableLossDb;
    var strong = radiusForBudget(downlinkBudgetDbm, -80);
    var reliable = radiusForBudget(downlinkBudgetDbm, -100);
    var fringe = radiusForBudget(downlinkBudgetDbm, receiver.sensitivityDbm);
    final talkOutFringe = fringe;
    var talkInLimited = false;

    if (isRepeater) {
      // Uplink (talk-in): user TX power + user net antenna gain + repeater net RX gain.
      // Path loss is reciprocal, so capping to min(talk-out, talk-in) estimates
      // usable two-way repeater coverage without overstating handheld reach.
      final uplinkBudgetDbm =
          erpDbm(receiver.txPowerWatts) +
          receiver.antennaGainDbi -
          receiver.cableLossDb +
          RfDefaults.repeaterRxNetGainDbi;
      final upStrong = radiusForBudget(uplinkBudgetDbm, -80);
      final upReliable = radiusForBudget(uplinkBudgetDbm, -100);
      final upFringe = radiusForBudget(
        uplinkBudgetDbm,
        RfDefaults.repeaterRxSensitivityDbm,
      );

      if (upFringe < fringe - 0.05 || upReliable < reliable - 0.05) {
        talkInLimited = true;
      }
      strong = math.min(strong, upStrong);
      reliable = math.min(reliable, upReliable);
      fringe = math.min(fringe, upFringe);
    }

    return RangeEstimate(
      strongKm: strong,
      reliableKm: math.max(reliable, strong),
      fringeKm: math.max(fringe, reliable),
      radioHorizonKm: horizon,
      model: model,
      isRepeater: isRepeater,
      talkInLimited: talkInLimited,
      talkOutFringeKm: isRepeater ? talkOutFringe : null,
      usedDefaultErp: usedDefaultErp,
      usedDefaultHaat: usedDefaultHaat,
      terrainEstimatedHaat: terrainEstimatedHaat,
    );
  }

  static double receivedPowerDbm({
    required double distanceKm,
    required double frequencyHz,
    required double erpWatts,
    required double haatMeters,
    required ReceiverProfile receiver,
    required TerrainPreset terrain,
  }) {
    final loss = pathLossDb(
      distanceKm: distanceKm,
      freqMhz: frequencyHz / 1e6,
      txHeightM: math.max(haatMeters, 3.0),
      rxHeightM: receiver.heightMeters,
      terrain: terrain,
    );
    return eirpDbmFromErp(erpWatts) +
        receiver.antennaGainDbi -
        receiver.cableLossDb -
        loss;
  }

  static ReceptionClass classify(double receivedDbm, ReceiverProfile receiver) {
    if (receivedDbm >= -80) return ReceptionClass.strong;
    if (receivedDbm >= -100) return ReceptionClass.reliable;
    if (receivedDbm >= receiver.sensitivityDbm) return ReceptionClass.fringe;
    return ReceptionClass.none;
  }

  static double _log10(num value) => math.log(value) / math.ln10;
}
