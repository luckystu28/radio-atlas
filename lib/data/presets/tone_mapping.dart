class ToneMapping {
  static const chirpTones = <double>[
    67.0, 69.3, 71.9, 74.4, 77.0, 79.7, 82.5, 85.4, 88.5, 91.5, 94.8, 97.4,
    100.0, 103.5, 107.2, 110.9, 114.8, 118.8, 123.0, 127.3, 131.8, 136.5, 141.3,
    146.2, 151.4, 156.7, 159.8, 162.2, 165.5, 167.9, 171.3, 173.8, 177.3, 179.9,
    183.5, 186.2, 189.9, 192.8, 196.6, 199.5, 203.5, 206.5, 210.7, 218.1, 225.7,
    229.1, 233.6, 241.8, 250.3, 254.1,
  ];

  static double? parseCtcss(String? raw) {
    if (raw == null) return null;
    final match = RegExp(r'(\d{2,3}(?:\.\d+)?)').firstMatch(raw);
    if (match == null) return null;
    final value = double.tryParse(match.group(1)!);
    if (value == null) return null;
    if (chirpTones.contains(value)) return value;
    // Snap to nearest valid CHIRP tone within 0.2 Hz.
    double? best;
    var bestDelta = 0.2;
    for (final tone in chirpTones) {
      final delta = (tone - value).abs();
      if (delta <= bestDelta) {
        best = tone;
        bestDelta = delta;
      }
    }
    return best;
  }

  static int? parseDtcs(String? raw) {
    if (raw == null) return null;
    final upper = raw.toUpperCase();
    if (!(upper.contains('DPL') ||
        upper.contains('DCS') ||
        upper.contains('DTCS') ||
        RegExp(r'^\d{3}$').hasMatch(raw.trim()))) {
      if (!upper.contains('D')) return null;
    }
    final match = RegExp(r'(\d{3})').firstMatch(raw);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  static String chirpMode(String mode, double frequencyHz) {
    final upper = mode.toUpperCase();
    if (upper.contains('WFM') || (frequencyHz >= 88e6 && frequencyHz < 108e6)) {
      return 'WFM';
    }
    if (upper.contains('NFM')) return 'NFM';
    if (upper == 'AM' || upper.contains('NAM')) return 'AM';
    if (upper.contains('DMR')) return 'DMR';
    if (upper.contains('P25')) return 'P25';
    if (upper.contains('D-STAR') || upper.contains('DV')) return 'DV';
    if (upper.contains('NXDN') || upper.contains('YSF')) return 'DIG';
    return 'FM';
  }

  static String unidenModulation(String mode, double frequencyHz) {
    final upper = mode.toUpperCase();
    if (frequencyHz < 30e6) return 'AM';
    if (frequencyHz >= 108e6 && frequencyHz < 137e6) return 'AM';
    if (frequencyHz >= 88e6 && frequencyHz < 108e6) return 'WFM';
    if (upper.contains('NFM') || upper.contains('P25') || upper.contains('DMR')) {
      return 'NFM';
    }
    if (upper.contains('AM')) return 'AM';
    return 'FM';
  }

  static String sdrDetector(String mode, double frequencyHz) {
    final mhz = frequencyHz / 1e6;
    if (mhz >= 88 && mhz < 108) return 'WFM';
    if (mhz >= 108 && mhz < 137) return 'AM';
    if (mhz < 30) return mode.toUpperCase().contains('USB') ? 'USB' : 'AM';
    if (mode.toUpperCase().contains('WFM')) return 'WFM';
    if (mode.toUpperCase().contains('AM')) return 'AM';
    return 'NFM';
  }

  static int sdrPlusPlusMode(String detector) {
    switch (detector) {
      case 'NFM':
        return 0;
      case 'WFM':
        return 1;
      case 'AM':
        return 2;
      case 'USB':
        return 4;
      case 'LSB':
        return 6;
      default:
        return 0;
    }
  }

  static double tuningStepKhz(double frequencyHz) {
    final mhz = frequencyHz / 1e6;
    if (mhz >= 108 && mhz < 137) return 25.0;
    if (mhz >= 700) return 12.5;
    if (mhz >= 400) return 12.5;
    return 5.0;
  }
}
