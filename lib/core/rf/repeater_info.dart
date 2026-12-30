import '../../data/models/frequency_record.dart';

/// One access code from a repeater listing.
class AccessCode {
  const AccessCode(this.kind, this.value);

  /// ctcss, dcs, cc, nac or ran.
  final String kind;
  final String value;

  bool get isTone => kind == 'ctcss' || kind == 'dcs';

  /// Short label such as `100.0`, `DCS 023` or `CC 1`.
  String get label => switch (kind) {
        'dcs' => 'DCS $value',
        'cc' => 'CC $value',
        'nac' => 'NAC $value',
        'ran' => 'RAN $value',
        _ => value,
      };

  @override
  bool operator ==(Object other) =>
      other is AccessCode && other.kind == kind && other.value == value;

  @override
  int get hashCode => Object.hash(kind, value);
}

/// Decoded repeater tone / access-code data.
///
/// HearHam rows are stored in `tone` as:
///   `100.0`                 encode tone only (legacy form, also used by NIFOG rows)
///   `DPL 023`               encode DCS code (legacy form)
///   `88.5|123.0`            encode and decode differ
///   `|100.0`                decode tone only
///   `100.0;CC 1/NAC 293`    tone plus colour code / NAC / RAN
///   `CC 1`                  colour code only
/// Several codes on one side are joined with `/`.
class RepeaterTones {
  const RepeaterTones({
    required this.encode,
    required this.decode,
    required this.access,
  });

  /// Codes the repeater transmits (downlink tone the radio hears).
  final List<AccessCode> encode;

  /// Codes the repeater listens for (uplink tone the radio sends), when listed separately.
  final List<AccessCode> decode;

  /// Colour codes, NAC and RAN values.
  final List<AccessCode> access;

  static const empty = RepeaterTones(encode: [], decode: [], access: []);

  static AccessCode? _code(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final dpl = RegExp(r'^(?:DPL|DCS)\s*(\d{2,3})$', caseSensitive: false).firstMatch(s);
    if (dpl != null) return AccessCode('dcs', dpl.group(1)!.padLeft(3, '0'));
    final cc = RegExp(r'^CC\s*(\d{1,2})$', caseSensitive: false).firstMatch(s);
    if (cc != null) return AccessCode('cc', cc.group(1)!);
    final nac = RegExp(r'^NAC\s*([0-9A-F]{3})$', caseSensitive: false).firstMatch(s);
    if (nac != null) return AccessCode('nac', nac.group(1)!.toUpperCase());
    final ran = RegExp(r'^RAN\s*(\d{1,2})$', caseSensitive: false).firstMatch(s);
    if (ran != null) return AccessCode('ran', ran.group(1)!);
    final ctcss = RegExp(r'^(\d{2,3}(?:\.\d+)?)$').firstMatch(s);
    if (ctcss != null) {
      final v = double.parse(ctcss.group(1)!);
      return AccessCode('ctcss', v.toStringAsFixed(1));
    }
    return null;
  }

  static List<AccessCode> _side(String raw) =>
      raw.split('/').map(_code).whereType<AccessCode>().toList();

  /// Parses a stored tone string. Unknown free text (for example imported
  /// values) is kept as a single CTCSS-like label only if it holds a tone.
  factory RepeaterTones.parse(String? tone, {String? dpl}) {
    final raw = (tone ?? '').trim();
    if (raw.isEmpty) {
      if (dpl != null && dpl.trim().isNotEmpty) {
        return RepeaterTones(encode: [AccessCode('dcs', dpl.trim().padLeft(3, '0'))], decode: const [], access: const []);
      }
      return empty;
    }
    final semi = raw.indexOf(';');
    final main = semi < 0 ? raw : raw.substring(0, semi);
    final extra = semi < 0 ? '' : raw.substring(semi + 1);
    List<AccessCode> encode;
    List<AccessCode> decode;
    final bar = main.indexOf('|');
    if (bar < 0) {
      encode = _side(main);
      decode = const [];
      if (encode.isEmpty && main.trim().isNotEmpty) {
        // Imported free text such as "Tone 100.0" or "D023".
        final d = RegExp(r'(?:DPL|DCS|D)\s*(\d{3})', caseSensitive: false).firstMatch(main);
        final c = RegExp(r'(\d{2,3}\.\d+)').firstMatch(main);
        if (d != null) {
          encode = [AccessCode('dcs', d.group(1)!)];
        } else if (c != null) {
          encode = [AccessCode('ctcss', double.parse(c.group(1)!).toStringAsFixed(1))];
        }
      }
    } else {
      encode = _side(main.substring(0, bar));
      decode = _side(main.substring(bar + 1));
    }
    final access = [
      ..._side(extra),
      ...encode.where((c) => !c.isTone),
      ...decode.where((c) => !c.isTone),
    ];
    final uniqueAccess = <AccessCode>[];
    for (final a in access) {
      if (!uniqueAccess.contains(a)) uniqueAccess.add(a);
    }
    encode = encode.where((c) => c.isTone).toList();
    decode = decode.where((c) => c.isTone).toList();
    if (encode.isEmpty && decode.isEmpty && dpl != null && dpl.trim().isNotEmpty && !dpl.contains('|')) {
      encode = [AccessCode('dcs', dpl.trim().padLeft(3, '0'))];
    }
    return RepeaterTones(encode: encode, decode: decode, access: uniqueAccess);
  }

  factory RepeaterTones.of(FrequencyRecord r) => RepeaterTones.parse(r.tone, dpl: r.dpl);

  bool get hasTone => encode.isNotEmpty || decode.isNotEmpty;

  bool get hasAny => hasTone || access.isNotEmpty;

  /// True when encode and decode are both listed and differ.
  bool get split =>
      encode.isNotEmpty && decode.isNotEmpty && !_same(encode, decode);

  static bool _same(List<AccessCode> a, List<AccessCode> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static String _join(List<AccessCode> codes, {bool pl = false}) => codes
      .map((c) => c.kind == 'ctcss' ? (pl ? 'PL ${c.value} Hz' : c.value) : c.label)
      .join(' / ');

  /// Compact label for list cards, for example `PL 100.0 Hz`, `DCS 023`,
  /// `TX 100.0 / RX 123.0` (TX = tone the repeater transmits, RX = tone it
  /// listens for) or `CC 1`.
  String? get cardLabel {
    if (split || (encode.isEmpty && decode.isNotEmpty)) {
      final tx = encode.isEmpty ? '—' : _join(encode);
      final rx = decode.isEmpty ? '—' : _join(decode);
      return 'TX $tx / RX $rx';
    }
    if (encode.isNotEmpty) return _join(encode, pl: true);
    if (access.isNotEmpty) return access.map((c) => c.label).join(' · ');
    return null;
  }

  /// Tone the radio should transmit to open the repeater (uplink).
  AccessCode? get uplinkTone => decode.isNotEmpty ? decode.first : (encode.isNotEmpty ? encode.first : null);

  /// Tone the radio should listen for (downlink).
  AccessCode? get downlinkTone => encode.isNotEmpty ? encode.first : (decode.isNotEmpty ? decode.first : null);

  String describe(List<AccessCode> codes) =>
      codes.isEmpty ? '—' : codes.map((c) => c.kind == 'ctcss' ? '${c.value} Hz CTCSS' : (c.kind == 'dcs' ? 'DCS ${c.value}' : c.label)).join(' / ');
}

/// Repeater helpers shared by list cards, the detail sheet and exports.
class RepeaterInfo {
  static bool isRepeater(FrequencyRecord r) {
    if (r.source == 'HearHam') return true;
    if ((r.notes ?? '').toLowerCase().contains('repeater')) return true;
    final input = r.inputFrequencyHz;
    return input != null && (input - r.frequencyHz).abs() > 1;
  }

  /// Signed offset in Hz (input minus output), or null when there is no input.
  static double? offsetHz(FrequencyRecord r) {
    if (r.offsetHz != null) return r.offsetHz;
    if (r.inputFrequencyHz != null) return r.inputFrequencyHz! - r.frequencyHz;
    return null;
  }

  /// `+5.000 MHz`, `−0.600 MHz`, or `Simplex` for a HearHam node with no offset.
  static String? offsetLabel(FrequencyRecord r) {
    final off = offsetHz(r);
    if (off == null || off.abs() < 1) {
      return isRepeater(r) ? 'Simplex' : null;
    }
    final sign = off > 0 ? '+' : '\u2212';
    return '$sign${(off.abs() / 1e6).toStringAsFixed(3)} MHz';
  }

  /// Direction word used by radio programmers.
  static String? duplexLabel(FrequencyRecord r) {
    final off = offsetHz(r);
    if (off == null || off.abs() < 1) return null;
    return off > 0 ? '+' : '−';
  }
}
