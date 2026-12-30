enum PresetFormat {
  chirpCsv,
  unidenSentinelCsv,
  whistlerEzScanCsv,
  dmrCodeplugCsv,
  sdrSharpXml,
  sdrPlusPlusJson,
  sdrPlusPlusCsv,
}

enum PresetBandFilter { all, dualBandHt, vhfOnly, uhfOnly, ham }

enum PresetSort { frequency, serviceType, distance, signal }

enum PresetSourceKind { currentFilter, state, county, repeaters, receivable, favorites, mapSelection }

class RadioProfile {
  const RadioProfile({
    required this.id,
    required this.label,
    required this.maxChannels,
    required this.defaultNameLength,
    required this.format,
  });

  final String id;
  final String label;
  final int maxChannels;
  final int defaultNameLength;
  final PresetFormat format;

  static const uv5r = RadioProfile(
    id: 'uv5r',
    label: 'Baofeng UV-5R (128 ch)',
    maxChannels: 128,
    defaultNameLength: 7,
    format: PresetFormat.chirpCsv,
  );

  static const chirpGeneric = RadioProfile(
    id: 'chirp',
    label: 'CHIRP generic (999 ch)',
    maxChannels: 999,
    defaultNameLength: 16,
    format: PresetFormat.chirpCsv,
  );

  static const sds100 = RadioProfile(
    id: 'sds100',
    label: 'Uniden SDS100/SDS200',
    maxChannels: 1000,
    defaultNameLength: 16,
    format: PresetFormat.unidenSentinelCsv,
  );

  static const trx1 = RadioProfile(
    id: 'trx1',
    label: 'Whistler TRX-1/TRX-2',
    maxChannels: 1000,
    defaultNameLength: 16,
    format: PresetFormat.whistlerEzScanCsv,
  );

  static const anytone = RadioProfile(
    id: 'anytone',
    label: 'AnyTone / OpenGD77 DMR',
    maxChannels: 4000,
    defaultNameLength: 16,
    format: PresetFormat.dmrCodeplugCsv,
  );

  static const all = [uv5r, chirpGeneric, sds100, trx1, anytone];
}

class PresetOptions {
  const PresetOptions({
    this.format = PresetFormat.chirpCsv,
    this.startChannel = 1,
    this.maxChannels = 128,
    this.nameLength = 8,
    this.bandFilter = PresetBandFilter.dualBandHt,
    this.excludeTrunked = true,
    this.excludeEncrypted = true,
    this.excludeOutOfBand = true,
    this.sort = PresetSort.frequency,
    this.includeRxOnlyBroadcast = false,
  });

  final PresetFormat format;
  final int startChannel;
  final int maxChannels;
  final int nameLength;
  final PresetBandFilter bandFilter;
  final bool excludeTrunked;
  final bool excludeEncrypted;
  final bool excludeOutOfBand;
  final PresetSort sort;
  final bool includeRxOnlyBroadcast;

  PresetOptions copyWith({
    PresetFormat? format,
    int? startChannel,
    int? maxChannels,
    int? nameLength,
    PresetBandFilter? bandFilter,
    bool? excludeTrunked,
    bool? excludeEncrypted,
    bool? excludeOutOfBand,
    PresetSort? sort,
    bool? includeRxOnlyBroadcast,
  }) {
    return PresetOptions(
      format: format ?? this.format,
      startChannel: startChannel ?? this.startChannel,
      maxChannels: maxChannels ?? this.maxChannels,
      nameLength: nameLength ?? this.nameLength,
      bandFilter: bandFilter ?? this.bandFilter,
      excludeTrunked: excludeTrunked ?? this.excludeTrunked,
      excludeEncrypted: excludeEncrypted ?? this.excludeEncrypted,
      excludeOutOfBand: excludeOutOfBand ?? this.excludeOutOfBand,
      sort: sort ?? this.sort,
      includeRxOnlyBroadcast: includeRxOnlyBroadcast ?? this.includeRxOnlyBroadcast,
    );
  }
}

class PresetPreviewRow {
  const PresetPreviewRow({
    required this.channel,
    required this.name,
    required this.frequencyMhz,
    required this.mode,
    required this.detail,
  });

  final int channel;
  final String name;
  final String frequencyMhz;
  final String mode;
  final String detail;
}

class GeneratedPreset {
  const GeneratedPreset({
    required this.format,
    required this.filename,
    required this.mimeType,
    required this.contents,
    required this.rows,
    required this.skipped,
    required this.warnings,
  });

  final PresetFormat format;
  final String filename;
  final String mimeType;
  final String contents;
  final List<PresetPreviewRow> rows;
  final int skipped;
  final List<String> warnings;
}

extension PresetFormatX on PresetFormat {
  String get label => switch (this) {
        PresetFormat.chirpCsv => 'CHIRP CSV',
        PresetFormat.unidenSentinelCsv => 'Uniden Sentinel / Favorites CSV',
        PresetFormat.whistlerEzScanCsv => 'Whistler / EZ Scan CSV',
        PresetFormat.dmrCodeplugCsv => 'DMR Codeplug Channel CSV',
        PresetFormat.sdrSharpXml => 'SDR# Frequency Manager XML',
        PresetFormat.sdrPlusPlusJson => 'SDR++ JSON',
        PresetFormat.sdrPlusPlusCsv => 'SDR++ CSV',
      };

  String get extension => switch (this) {
        PresetFormat.sdrSharpXml => 'xml',
        PresetFormat.sdrPlusPlusJson => 'json',
        _ => 'csv',
      };

  String get mimeType => switch (this) {
        PresetFormat.sdrSharpXml => 'application/xml',
        PresetFormat.sdrPlusPlusJson => 'application/json',
        _ => 'text/csv',
      };
}
