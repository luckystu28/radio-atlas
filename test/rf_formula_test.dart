import 'package:flutter_test/flutter_test.dart';
import 'package:radio_atlas/core/rf/propagation.dart';
import 'package:radio_atlas/core/rf/receiver_profile.dart';

void main() {
  // Hata at 1 km; hb = 30 m, hm = 1.5 m. Egli at 10 km.
  final cases = <int, Map<TerrainPreset, double>>{
    150: {
      TerrainPreset.urban: 106.12,
      TerrainPreset.suburban: 99.65,
      TerrainPreset.rural: 82.43,
    },
    450: {
      TerrainPreset.urban: 118.56,
      TerrainPreset.suburban: 110.25,
      TerrainPreset.rural: 92.60,
    },
    850: {
      TerrainPreset.urban: 125.76,
      TerrainPreset.suburban: 115.96,
      TerrainPreset.rural: 97.49,
    },
  };

  cases.forEach((frequency, expected) {
    test('Hata matches textbook values at $frequency MHz', () {
      expected.forEach((terrain, loss) {
        expect(
          RfPropagation.hataDb(
            freqMhz: frequency.toDouble(),
            txHeightM: 30,
            rxHeightM: 1.5,
            distanceKm: 1,
            terrain: terrain,
          ),
          closeTo(loss, 0.02),
          reason: terrain.name,
        );
      });
    });
  });

  final egli = <int, double>{150: 138.42, 450: 147.96, 850: 153.48};
  egli.forEach((frequency, expected) {
    test('Egli matches the metric formula at $frequency MHz', () {
      expect(
        RfPropagation.egliDb(
          freqMhz: frequency.toDouble(),
          txHeightM: 30,
          rxHeightM: 1.5,
          distanceKm: 10,
        ),
        closeTo(expected, 0.02),
      );
    });
  });

  test('Egli clamps zero and negative frequencies', () {
    double loss(double f) => RfPropagation.egliDb(
      freqMhz: f,
      txHeightM: 30,
      rxHeightM: 1.5,
      distanceKm: 10,
    );
    for (final f in [0.0, -1.0, -450.0]) {
      expect(loss(f).isFinite, isTrue);
      expect(loss(f), closeTo(loss(0.1), 0.0001));
    }
  });
}
