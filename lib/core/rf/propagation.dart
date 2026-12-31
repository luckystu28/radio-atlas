import 'dart:math' as math;

import 'receiver_profile.dart';

enum ReceptionClass { strong, reliable, fringe, none }

class RangeEstimate {
  const RangeEstimate({
    required this.strongKm,
    required this.reliableKm,
    required this.fringeKm,
    required this.radioHorizonKm,
    required this.model,
  });

  final double strongKm;
  final double reliableKm;
  final double fringeKm;
  final double radioHorizonKm;
  final String model;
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

/// RF helpers: radio horizon, FSPL, Okumura-Hata, and Egli.
class RfPropagation {
  static double radioHorizonKm(double txHeightM, double rxHeightM) {
    final ht = math.max(txHeightM, 1.0);
    final hr = math.max(rxHeightM, 1.0);
    return 3.57 * (math.sqrt(ht) + math.sqrt(hr));
  }

  static double fsplDb(double distanceKm, double freqMhz) {
    final d = math.max(distanceKm, 0.01);
    final f = math.max(freqMhz, 0.1);
    return 20 * _log10(d) + 20 * _log10(f) + 32.44;
  }

  /// Okumura-Hata, valid roughly 150-1500 MHz, 1-20 km, urban base.
  static double hataDb({
    required double freqMhz,
    required double txHeightM,
    required double rxHeightM,
    required double distanceKm,
    required TerrainPreset terrain,
  }) {
    final f = freqMhz.clamp(150.0, 1500.0);
    final hb = txHeightM.clamp(30.0, 200.0);
    final hm = rxHeightM.clamp(1.0, 10.0);
    final d = math.max(distanceKm, 0.1);
    final aHm = (1.1 * _log10(f) - 0.7) * hm - (1.56 * _log10(f) - 0.8);
    var lu = 69.55 +
        26.16 * _log10(f) -
        13.82 * _log10(hb) -
        aHm +
        (44.9 - 6.55 * _log10(hb)) * _log10(d);
    if (terrain == TerrainPreset.suburban) {
      lu = lu - 2 * math.pow(_log10(f / 28.0), 2) - 5.4;
    } else if (terrain == TerrainPreset.rural ||
        terrain == TerrainPreset.lineOfSight) {
      lu = lu - 4.78 * math.pow(_log10(f), 2) + 18.33 * _log10(f) - 40.94;
    }
    return lu;
  }

  /// Egli VHF/UHF approximation with 40 dB/decade beyond 1 km.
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
    if (terrain == TerrainPreset.lineOfSight) {
      return fsplDb(distanceKm, freqMhz) + terrain.clutterLossDb;
    }
    if (freqMhz >= 150 && freqMhz <= 1500 && distanceKm >= 1) {
      return hataDb(
            freqMhz: freqMhz,
            txHeightM: txHeightM,
            rxHeightM: rxHeightM,
            distanceKm: distanceKm,
            terrain: terrain,
          ) +
          0.25 * terrain.clutterLossDb;
    }
    return egliDb(
          freqMhz: freqMhz,
          txHeightM: txHeightM,
          rxHeightM: rxHeightM,
          distanceKm: distanceKm,
        ) +
        terrain.clutterLossDb;
  }

  static double erpDbm(double erpWatts) {
    final watts = math.max(erpWatts, 0.001);
    return 10 * _log10(watts) + 30.0;
  }

  static RangeEstimate estimateRanges({
    required double frequencyHz,
    required double erpWatts,
    required double haatMeters,
    required ReceiverProfile receiver,
    required TerrainPreset terrain,
  }) {
    final freqMhz = frequencyHz / 1e6;
    final txHeight = math.max(haatMeters, 3.0);
    final horizon = radioHorizonKm(txHeight, receiver.heightMeters);
    final model = terrain == TerrainPreset.lineOfSight
        ? 'FSPL + radio horizon'
        : (freqMhz >= 150 && freqMhz <= 1500
            ? 'Okumura-Hata + clutter'
            : 'Egli + clutter');

    double radiusFor(double thresholdDbm) {
      var lo = 0.05;
      var hi = math.max(horizon * 1.15, 1.0);
      for (var i = 0; i < 28; i++) {
        final mid = (lo + hi) / 2;
        final pr = receivedPowerDbm(
          distanceKm: mid,
          frequencyHz: frequencyHz,
          erpWatts: erpWatts,
          haatMeters: txHeight,
          receiver: receiver,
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

    final strong = radiusFor(-80);
    final reliable = radiusFor(-100);
    final fringe = radiusFor(receiver.sensitivityDbm);
    return RangeEstimate(
      strongKm: strong,
      reliableKm: math.max(reliable, strong),
      fringeKm: math.max(fringe, reliable),
      radioHorizonKm: horizon,
      model: model,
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
    return erpDbm(erpWatts) +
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
