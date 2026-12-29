String formatMhz(double hz, {int digits = 4}) {
  final mhz = hz / 1e6;
  if (mhz >= 100) return mhz.toStringAsFixed(digits.clamp(3, 6));
  if (mhz >= 1) return mhz.toStringAsFixed(digits.clamp(4, 6));
  return '${(hz / 1e3).toStringAsFixed(1)} kHz';
}

String formatHzCompact(double hz) {
  if (hz >= 1e6) return '${formatMhz(hz)} MHz';
  if (hz >= 1e3) return '${(hz / 1e3).toStringAsFixed(1)} kHz';
  return '${hz.toStringAsFixed(0)} Hz';
}

/// 1234567 -> 1,234,567
String formatCount(int value) => value.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (m) => '${m[1]},',
);

/// True when every word typed appears in [text], so "lancaster pa" finds
/// "Lancaster County, PA".
bool matchesWords(String text, String query) {
  final hay = text.toLowerCase();
  return query
      .toLowerCase()
      .split(RegExp(r'[\s,]+'))
      .where((w) => w.isNotEmpty)
      .every(hay.contains);
}

/// Short count for map bubbles: 950, 4.2k, 81k.
String formatShort(int value) {
  if (value < 1000) return '$value';
  final k = value / 1000;
  return k < 10 ? '${k.toStringAsFixed(1)}k' : '${k.round()}k';
}

/// Frequency with its unit: "155.3400 MHz" or "1020.0 kHz".
String formatFrequency(double hz) => hz >= 1e6 && !(hz < 1.8e6)
    ? '${formatMhz(hz)} MHz'
    : '${(hz / 1e3).toStringAsFixed(0)} kHz';

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String formatKm(double km) {
  if (km < 1) return '${(km * 1000).toStringAsFixed(0)} m';
  if (km < 10) return '${km.toStringAsFixed(2)} km';
  return '${km.toStringAsFixed(1)} km';
}

String formatBearing(double degrees) {
  const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  final idx = ((degrees % 360) / 45).round() % 8;
  return '${degrees.toStringAsFixed(0)}° ${dirs[idx]}';
}

String truncateName(String value, int maxChars) {
  final cleaned = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (cleaned.length <= maxChars) return cleaned;
  return cleaned.substring(0, maxChars);
}
