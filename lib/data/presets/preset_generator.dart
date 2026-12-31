import 'dart:convert';

import '../../core/csv.dart';
import '../../core/formatters.dart';
import '../../core/geo/geo_math.dart';
import '../../core/rf/propagation.dart';
import '../../core/rf/repeater_info.dart';
import '../../core/rf/receiver_profile.dart';
import '../models/frequency_record.dart';
import 'preset_models.dart';
import 'tone_mapping.dart';

/// Readable tone text for exports that show the stored tone, when the stored
/// value uses the encode/decode format. Null for plain legacy values.
String? structuredToneLabel(FrequencyRecord record) {
  final raw = record.tone ?? '';
  if (!raw.contains('|') && !raw.contains(';') && !raw.startsWith('CC ') && !raw.startsWith('NAC ') && !raw.startsWith('RAN ')) {
    return null;
  }
  return RepeaterTones.of(record).cardLabel;
}

class PresetGenerator {
  static const chirpHeader = [
    'Location',
    'Name',
    'Frequency',
    'Duplex',
    'Offset',
    'Tone',
    'rToneFreq',
    'cToneFreq',
    'DtcsCode',
    'DtcsPolarity',
    'RxDtcsCode',
    'CrossMode',
    'Mode',
    'TStep',
    'Skip',
    'Power',
    'Comment',
    'URCALL',
    'RPT1CALL',
    'RPT2CALL',
    'DVCODE',
  ];

  static const unidenHeader = [
    'Name',
    'Frequency',
    'Modulation',
    'CTCSS/DCS',
    'Service Type',
    'Delay',
    'Lockout',
    'Priority',
    'Attenuator',
    'Latitude',
    'Longitude',
    'Range',
    'Comment',
  ];

  static const whistlerHeader = [
    'Alpha Tag',
    'Frequency',
    'Mode',
    'Service Type',
    'Delay',
    'Lockout',
    'Priority',
    'Attenuator',
    'Comment',
  ];

  static const dmrHeader = [
    'Channel Number',
    'Channel Name',
    'Rx Frequency',
    'Tx Frequency',
    'Channel Type',
    'Color Code',
    'Time Slot',
    'Talkgroup',
    'Power',
    'Bandwidth',
    'Comment',
  ];

  GeneratedPreset generate({
    required List<FrequencyRecord> records,
    required PresetOptions options,
    GeoPoint? origin,
    ReceiverProfile receiver = ReceiverProfile.handheld,
    TerrainPreset terrain = TerrainPreset.suburban,
  }) {
    final warnings = <String>[];
    var skipped = 0;
    final filtered = <FrequencyRecord>[];
    for (final record in records) {
      if (!_accept(record, options)) {
        skipped++;
        continue;
      }
      filtered.add(record);
    }
    _sort(filtered, options.sort, origin, receiver, terrain);

    final limited = <FrequencyRecord>[];
    for (final record in filtered) {
      if (limited.length >= options.maxChannels) {
        skipped += filtered.length - limited.length;
        warnings.add(
          'Channel limit ${options.maxChannels} reached; remaining memories were omitted.',
        );
        break;
      }
      limited.add(record);
    }

    switch (options.format) {
      case PresetFormat.chirpCsv:
        return _chirp(limited, options, skipped, warnings);
      case PresetFormat.unidenSentinelCsv:
        return _uniden(limited, options, skipped, warnings);
      case PresetFormat.whistlerEzScanCsv:
        return _whistler(limited, options, skipped, warnings);
      case PresetFormat.dmrCodeplugCsv:
        return _dmr(limited, options, skipped, warnings);
      case PresetFormat.sdrSharpXml:
        return _sdrSharp(limited, options, skipped, warnings);
      case PresetFormat.sdrPlusPlusJson:
        return _sdrPlusPlusJson(limited, options, skipped, warnings);
      case PresetFormat.sdrPlusPlusCsv:
        return _sdrPlusPlusCsv(limited, options, skipped, warnings);
    }
  }

  bool _accept(FrequencyRecord record, PresetOptions options) {
    if (options.excludeEncrypted && record.looksEncrypted) return false;
    if (options.excludeTrunked && record.looksTrunked) return false;
    if (!options.includeRxOnlyBroadcast &&
        record.serviceType == 'Broadcast FM/AM' &&
        options.format != PresetFormat.sdrSharpXml &&
        options.format != PresetFormat.sdrPlusPlusJson &&
        options.format != PresetFormat.sdrPlusPlusCsv) {
      // Broadcast can still be programmed as RX-only memories when requested.
      if (options.bandFilter == PresetBandFilter.dualBandHt) return false;
    }
    switch (options.bandFilter) {
      case PresetBandFilter.all:
        break;
      case PresetBandFilter.dualBandHt:
        if (!FrequencyBand.isDualBandHt(record.frequencyHz)) return false;
      case PresetBandFilter.vhfOnly:
        if (!FrequencyBand.isVhf(record.frequencyHz)) return false;
      case PresetBandFilter.uhfOnly:
        if (!FrequencyBand.isUhf(record.frequencyHz)) return false;
      case PresetBandFilter.ham:
        final mhz = record.frequencyMhz;
        final ham = (mhz >= 144 && mhz <= 148) || (mhz >= 420 && mhz <= 450);
        if (!ham) return false;
    }
    if (options.excludeOutOfBand &&
        options.bandFilter == PresetBandFilter.dualBandHt &&
        !FrequencyBand.isDualBandHt(record.frequencyHz)) {
      return false;
    }
    return true;
  }

  void _sort(
    List<FrequencyRecord> records,
    PresetSort sort,
    GeoPoint? origin,
    ReceiverProfile receiver,
    TerrainPreset terrain,
  ) {
    switch (sort) {
      case PresetSort.frequency:
        records.sort((a, b) => a.frequencyHz.compareTo(b.frequencyHz));
      case PresetSort.serviceType:
        records.sort((a, b) {
          final cmp = a.serviceType.compareTo(b.serviceType);
          return cmp != 0 ? cmp : a.frequencyHz.compareTo(b.frequencyHz);
        });
      case PresetSort.distance:
        if (origin == null) {
          records.sort((a, b) => a.frequencyHz.compareTo(b.frequencyHz));
          return;
        }
        records.sort((a, b) => _distance(a, origin).compareTo(_distance(b, origin)));
      case PresetSort.signal:
        if (origin == null) {
          records.sort((a, b) => a.frequencyHz.compareTo(b.frequencyHz));
          return;
        }
        records.sort((a, b) {
          final sa = _signal(a, origin, receiver, terrain);
          final sb = _signal(b, origin, receiver, terrain);
          return sb.compareTo(sa);
        });
    }
  }

  double _distance(FrequencyRecord record, GeoPoint origin) {
    if (!record.hasLocation) return 1e9;
    return GeoMath.distanceKm(origin, GeoPoint(record.latitude!, record.longitude!));
  }

  double _signal(
    FrequencyRecord record,
    GeoPoint origin,
    ReceiverProfile receiver,
    TerrainPreset terrain,
  ) {
    if (!record.hasLocation) return -200;
    final dist = _distance(record, origin);
    return RfPropagation.receivedPowerDbm(
      distanceKm: dist,
      frequencyHz: record.frequencyHz,
      erpWatts: record.erpWatts ?? 25,
      haatMeters: record.haatMeters ?? 30,
      receiver: receiver,
      terrain: terrain,
    );
  }

  String _name(FrequencyRecord record, int length) {
    final raw = record.callsign?.trim().isNotEmpty == true
        ? record.callsign!
        : (record.agency ?? record.licensee ?? record.displayName);
    return truncateName(raw.replaceAll(',', ' '), length);
  }

  GeneratedPreset _chirp(
    List<FrequencyRecord> records,
    PresetOptions options,
    int skipped,
    List<String> warnings,
  ) {
    final rows = <List<Object?>>[chirpHeader];
    final preview = <PresetPreviewRow>[];
    for (var i = 0; i < records.length; i++) {
      final record = records[i];
      final channel = options.startChannel + i;
      final duplex = _duplex(record);
      final offsetMhz = _offsetMhz(record);
      final tones = RepeaterTones.of(record);
      final structured = (record.tone ?? '').contains('|') || (record.tone ?? '').contains(';');
      // Uplink tone (what the radio transmits) is the repeater's decode tone
      // when HearHam lists one; the downlink tone is what the repeater transmits.
      final up = tones.uplinkTone;
      final down = tones.downlinkTone;
      final ctcss = structured
          ? (up?.kind == 'ctcss' ? double.parse(up!.value) : null)
          : ToneMapping.parseCtcss(record.tone);
      final downCtcss = structured && down?.kind == 'ctcss' ? double.parse(down!.value) : ctcss;
      final dtcs = structured
          ? (up?.kind == 'dcs' ? int.parse(up!.value) : null)
          : ToneMapping.parseDtcs(record.dpl ?? record.tone);
      final downDtcs = structured && down?.kind == 'dcs' ? int.parse(down!.value) : dtcs;
      var toneMode = '';
      var rtone = 88.5;
      var ctone = 88.5;
      var dtcsCode = 23;
      var rxDtcsCode = 23;
      var crossMode = 'Tone->Tone';
      final mixed = structured &&
          up != null &&
          down != null &&
          up.kind != down.kind &&
          (up.kind == 'ctcss' || up.kind == 'dcs') &&
          (down.kind == 'ctcss' || down.kind == 'dcs');
      if (mixed) {
        // One direction is CTCSS and the other is DCS: CHIRP "Cross" mode.
        // Left of CrossMode is what the radio transmits (uplink), right is
        // what it receives (downlink).
        toneMode = 'Cross';
        if (up.kind == 'ctcss') {
          // TX CTCSS, RX DCS -> Tone->DTCS
          rtone = double.parse(up.value);
          ctone = rtone;
          rxDtcsCode = int.parse(down.value);
          dtcsCode = rxDtcsCode;
          crossMode = 'Tone->DTCS';
        } else {
          // TX DCS, RX CTCSS -> DTCS->Tone
          dtcsCode = int.parse(up.value);
          rxDtcsCode = dtcsCode;
          ctone = double.parse(down.value);
          rtone = ctone;
          crossMode = 'DTCS->Tone';
        }
      } else if (dtcs != null && (downDtcs != null || !structured)) {
        toneMode = 'DTCS';
        dtcsCode = dtcs;
      } else if (ctcss != null) {
        toneMode = record.inputFrequencyHz != null ? 'Tone' : 'TSQL';
        rtone = ctcss;
        ctone = downCtcss ?? ctcss;
      } else if (structured && downCtcss != null) {
        // Repeater sends a CTCSS tone but expects none: listen for it only.
        toneMode = 'TSQL';
        rtone = downCtcss;
        ctone = downCtcss;
      }
      final mode = ToneMapping.chirpMode(record.mode, record.frequencyHz);
      final name = _name(record, options.nameLength);
      rows.add([
        channel,
        name,
        record.frequencyMhz.toStringAsFixed(6),
        duplex.duplex,
        offsetMhz.toStringAsFixed(6),
        toneMode,
        rtone.toStringAsFixed(1),
        ctone.toStringAsFixed(1),
        dtcsCode.toString().padLeft(3, '0'),
        'NN',
        (mixed ? rxDtcsCode : (downDtcs ?? dtcsCode)).toString().padLeft(3, '0'),
        crossMode,
        mode,
        ToneMapping.tuningStepKhz(record.frequencyHz).toStringAsFixed(2),
        '',
        '5.0W',
        _comment(record),
        '',
        '',
        '',
        '',
      ]);
      preview.add(
        PresetPreviewRow(
          channel: channel,
          name: name,
          frequencyMhz: record.frequencyMhz.toStringAsFixed(6),
          mode: mode,
          detail: '${duplex.duplex.isEmpty ? 'simplex' : duplex.duplex} ${toneMode.isEmpty ? 'CSQ' : toneMode}',
        ),
      );
    }
    return GeneratedPreset(
      format: PresetFormat.chirpCsv,
      filename: 'radio_atlas_chirp.csv',
      mimeType: PresetFormat.chirpCsv.mimeType,
      contents: CsvCodecUtil.encode(rows, textColumns: {'Name', 'CrossMode', 'Mode', 'Comment'}),
      rows: preview,
      skipped: skipped,
      warnings: warnings,
    );
  }

  GeneratedPreset _uniden(
    List<FrequencyRecord> records,
    PresetOptions options,
    int skipped,
    List<String> warnings,
  ) {
    final rows = <List<Object?>>[unidenHeader];
    final preview = <PresetPreviewRow>[];
    for (var i = 0; i < records.length; i++) {
      final record = records[i];
      final channel = options.startChannel + i;
      final name = _name(record, options.nameLength.clamp(1, 16));
      final modulation = ToneMapping.unidenModulation(record.mode, record.frequencyHz);
      rows.add([
        name,
        record.frequencyMhz.toStringAsFixed(6),
        modulation,
        structuredToneLabel(record) ?? record.tone ?? record.dpl ?? record.nac ?? 'Search',
        record.serviceType,
        '2',
        'Off',
        'Off',
        'Off',
        record.latitude?.toStringAsFixed(5) ?? '',
        record.longitude?.toStringAsFixed(5) ?? '',
        '0',
        _comment(record),
      ]);
      preview.add(
        PresetPreviewRow(
          channel: channel,
          name: name,
          frequencyMhz: record.frequencyMhz.toStringAsFixed(6),
          mode: modulation,
          detail: record.serviceType,
        ),
      );
    }
    return GeneratedPreset(
      format: PresetFormat.unidenSentinelCsv,
      filename: 'radio_atlas_uniden_favorites.csv',
      mimeType: PresetFormat.unidenSentinelCsv.mimeType,
      contents: CsvCodecUtil.encode(rows, textColumns: {'Name', 'Modulation', 'CTCSS/DCS', 'Service Type', 'Comment'}),
      rows: preview,
      skipped: skipped,
      warnings: warnings,
    );
  }

  GeneratedPreset _whistler(
    List<FrequencyRecord> records,
    PresetOptions options,
    int skipped,
    List<String> warnings,
  ) {
    final rows = <List<Object?>>[whistlerHeader];
    final preview = <PresetPreviewRow>[];
    for (var i = 0; i < records.length; i++) {
      final record = records[i];
      final channel = options.startChannel + i;
      final name = _name(record, options.nameLength.clamp(1, 16));
      final mode = ToneMapping.unidenModulation(record.mode, record.frequencyHz);
      rows.add([
        name,
        record.frequencyMhz.toStringAsFixed(4),
        mode,
        record.serviceType,
        '2',
        'Off',
        'Off',
        'Off',
        _comment(record),
      ]);
      preview.add(
        PresetPreviewRow(
          channel: channel,
          name: name,
          frequencyMhz: record.frequencyMhz.toStringAsFixed(4),
          mode: mode,
          detail: record.serviceType,
        ),
      );
    }
    return GeneratedPreset(
      format: PresetFormat.whistlerEzScanCsv,
      filename: 'radio_atlas_ezscan.csv',
      mimeType: PresetFormat.whistlerEzScanCsv.mimeType,
      contents: CsvCodecUtil.encode(rows, textColumns: {'Alpha Tag', 'Mode', 'Service Type', 'Comment'}),
      rows: preview,
      skipped: skipped,
      warnings: warnings,
    );
  }

  GeneratedPreset _dmr(
    List<FrequencyRecord> records,
    PresetOptions options,
    int skipped,
    List<String> warnings,
  ) {
    final rows = <List<Object?>>[dmrHeader];
    final preview = <PresetPreviewRow>[];
    for (var i = 0; i < records.length; i++) {
      final record = records[i];
      final channel = options.startChannel + i;
      final name = _name(record, options.nameLength.clamp(1, 16));
      final digital = record.mode.toUpperCase().contains('DMR');
      final tx = record.inputFrequencyHz ?? record.frequencyHz;
      rows.add([
        channel,
        name,
        record.frequencyMhz.toStringAsFixed(6),
        (tx / 1e6).toStringAsFixed(6),
        digital ? 'Digital' : 'Analog',
        record.colorCode ?? (digital ? '1' : ''),
        digital ? '1' : '',
        digital ? '9' : '',
        'High',
        digital ? '12.5' : '12.5',
        _comment(record),
      ]);
      preview.add(
        PresetPreviewRow(
          channel: channel,
          name: name,
          frequencyMhz: record.frequencyMhz.toStringAsFixed(6),
          mode: digital ? 'DMR' : record.mode,
          detail: 'CC ${record.colorCode ?? (digital ? '1' : '-')} TX ${(tx / 1e6).toStringAsFixed(4)}',
        ),
      );
    }
    return GeneratedPreset(
      format: PresetFormat.dmrCodeplugCsv,
      filename: 'radio_atlas_dmr_channels.csv',
      mimeType: PresetFormat.dmrCodeplugCsv.mimeType,
      contents: CsvCodecUtil.encode(rows, textColumns: {'Channel Name', 'Channel Type', 'Color Code', 'Comment'}),
      rows: preview,
      skipped: skipped,
      warnings: warnings,
    );
  }

  GeneratedPreset _sdrSharp(
    List<FrequencyRecord> records,
    PresetOptions options,
    int skipped,
    List<String> warnings,
  ) {
    final buffer = StringBuffer()
      ..writeln('<?xml version="1.0"?>')
      ..writeln('<ArrayOfMemoryEntry>');
    final preview = <PresetPreviewRow>[];
    for (var i = 0; i < records.length; i++) {
      final record = records[i];
      final name = _escapeXml(_name(record, options.nameLength.clamp(1, 32)));
      final detector = ToneMapping.sdrDetector(record.mode, record.frequencyHz);
      buffer
        ..writeln('  <MemoryEntry>')
        ..writeln('    <IsFavourite>${record.isFavorite}</IsFavourite>')
        ..writeln('    <Name>$name</Name>')
        ..writeln('    <GroupName>${_escapeXml(record.serviceType)}</GroupName>')
        ..writeln('    <Frequency>${record.frequencyHz.round()}</Frequency>')
        ..writeln('    <DetectorType>$detector</DetectorType>')
        ..writeln('    <Shift>0</Shift>')
        ..writeln('  </MemoryEntry>');
      preview.add(
        PresetPreviewRow(
          channel: options.startChannel + i,
          name: name,
          frequencyMhz: record.frequencyMhz.toStringAsFixed(6),
          mode: detector,
          detail: record.serviceType,
        ),
      );
    }
    buffer.writeln('</ArrayOfMemoryEntry>');
    return GeneratedPreset(
      format: PresetFormat.sdrSharpXml,
      filename: 'radio_atlas_sdrsharp.xml',
      mimeType: PresetFormat.sdrSharpXml.mimeType,
      contents: buffer.toString(),
      rows: preview,
      skipped: skipped,
      warnings: warnings,
    );
  }

  GeneratedPreset _sdrPlusPlusJson(
    List<FrequencyRecord> records,
    PresetOptions options,
    int skipped,
    List<String> warnings,
  ) {
    final bookmarks = <String, Object?>{};
    final preview = <PresetPreviewRow>[];
    for (var i = 0; i < records.length; i++) {
      final record = records[i];
      final name = _name(record, options.nameLength.clamp(1, 32));
      final detector = ToneMapping.sdrDetector(record.mode, record.frequencyHz);
      bookmarks[name] = {
        'frequency': record.frequencyHz.round(),
        'bandwidth': detector == 'WFM' ? 150000 : (detector == 'AM' ? 10000 : 12500),
        'mode': ToneMapping.sdrPlusPlusMode(detector),
        'selected': true,
      };
      preview.add(
        PresetPreviewRow(
          channel: options.startChannel + i,
          name: name,
          frequencyMhz: record.frequencyMhz.toStringAsFixed(6),
          mode: detector,
          detail: record.serviceType,
        ),
      );
    }
    return GeneratedPreset(
      format: PresetFormat.sdrPlusPlusJson,
      filename: 'radio_atlas_sdrpp.json',
      mimeType: PresetFormat.sdrPlusPlusJson.mimeType,
      contents: const JsonEncoder.withIndent('  ').convert({'bookmarks': bookmarks}),
      rows: preview,
      skipped: skipped,
      warnings: warnings,
    );
  }

  GeneratedPreset _sdrPlusPlusCsv(
    List<FrequencyRecord> records,
    PresetOptions options,
    int skipped,
    List<String> warnings,
  ) {
    final rows = <List<Object?>>[
      ['name', 'frequency', 'mode', 'bandwidth'],
    ];
    final preview = <PresetPreviewRow>[];
    for (var i = 0; i < records.length; i++) {
      final record = records[i];
      final name = _name(record, options.nameLength.clamp(1, 32));
      final detector = ToneMapping.sdrDetector(record.mode, record.frequencyHz);
      rows.add([
        name,
        record.frequencyHz.round(),
        detector,
        detector == 'WFM' ? 150000 : 12500,
      ]);
      preview.add(
        PresetPreviewRow(
          channel: options.startChannel + i,
          name: name,
          frequencyMhz: record.frequencyMhz.toStringAsFixed(6),
          mode: detector,
          detail: record.serviceType,
        ),
      );
    }
    return GeneratedPreset(
      format: PresetFormat.sdrPlusPlusCsv,
      filename: 'radio_atlas_sdrpp.csv',
      mimeType: PresetFormat.sdrPlusPlusCsv.mimeType,
      contents: CsvCodecUtil.encode(rows, textColumns: {'name', 'mode'}),
      rows: preview,
      skipped: skipped,
      warnings: warnings,
    );
  }

  ({String duplex, double splitTx}) _duplex(FrequencyRecord record) {
    final offset = record.offsetHz ??
        ((record.inputFrequencyHz ?? record.frequencyHz) - record.frequencyHz);
    if (record.inputFrequencyHz != null &&
        (offset.abs() < 1 ||
            ((record.inputFrequencyHz! - record.frequencyHz) - offset).abs() > 1)) {
      return (duplex: 'split', splitTx: record.inputFrequencyHz!);
    }
    if (offset > 1000) return (duplex: '+', splitTx: record.frequencyHz + offset);
    if (offset < -1000) return (duplex: '-', splitTx: record.frequencyHz + offset);
    return (duplex: '', splitTx: record.frequencyHz);
  }

  double _offsetMhz(FrequencyRecord record) {
    final duplex = _duplex(record);
    if (duplex.duplex == 'split') {
      return duplex.splitTx / 1e6;
    }
    final offset = record.offsetHz ??
        ((record.inputFrequencyHz ?? record.frequencyHz) - record.frequencyHz);
    return offset.abs() / 1e6;
  }

  String _comment(FrequencyRecord record) {
    return [
      record.serviceType,
      record.countyName,
      record.stateCode,
      if (record.notes != null) record.notes,
    ].whereType<String>().where((s) => s.isNotEmpty).join(' | ');
  }

  String _escapeXml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
