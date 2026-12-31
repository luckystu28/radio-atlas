import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_controller.dart';
import '../../core/formatters.dart';
import '../../core/rf/repeater_info.dart';
import '../../core/rf/propagation.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/frequency_record.dart';
import '../../widgets/ui_kit.dart';
import '../../widgets/wave_background.dart';
import '../presets/presets_page.dart';

Future<void> showFrequencyDetail(BuildContext context, FrequencyRecord record) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    clipBehavior: Clip.antiAlias,
    builder: (_) => FrequencyDetailSheet(record: record),
  );
}

class FrequencyDetailSheet extends StatelessWidget {
  const FrequencyDetailSheet({super.key, required this.record});

  final FrequencyRecord record;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final live = record.id == null
        ? record
        : (controller.services.db.byId(record.id!) ?? record);
    final range = controller.rangeFor(live);
    final link = controller.linkFor(live);
    final color = serviceColor(live.serviceType);
    final freq = formatFrequency(live.frequencyHz);
    final split = freq.lastIndexOf(' ');
    final value = split < 0 ? freq : freq.substring(0, split);
    final unit = split < 0 ? '' : freq.substring(split + 1);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      builder: (context, scroll) {
        return ListView(
          controller: scroll,
          padding: EdgeInsets.zero,
          children: [
            ClipRect(
              child: WaveGradientBackground(
                intensity: 0.9,
                waveAlignment: 0.85,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            gradient: AppTheme.accentGradient,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Flexible(
                            child: Text(
                              value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.mono(
                                size: 38,
                                weight: FontWeight.w700,
                                letterSpacing: -1,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            unit,
                            style: AppTheme.mono(
                              size: 16,
                              weight: FontWeight.w500,
                              color: AppTheme.teal,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        live.displayName,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontSize: 17),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        key: const ValueKey('detail-tag-chips'),
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _backedTag(
                            ServiceChip(
                              label: live.serviceType,
                              color: Color.lerp(
                                color,
                                AppTheme.textPrimary,
                                0.5,
                              )!,
                            ),
                          ),
                          _backedTag(
                            ServiceChip(
                              label: live.mode,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          if (live.placeName.isNotEmpty)
                            _backedTag(
                              ServiceChip(
                                label: live.placeName,
                                color: Color.lerp(
                                  AppTheme.cyan,
                                  AppTheme.textPrimary,
                                  0.5,
                                )!,
                                icon: Icons.place_outlined,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.pageInset,
                AppTheme.sectionGap + 4,
                AppTheme.pageInset,
                32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    key: const ValueKey('detail-action-buttons'),
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      GradientButton(
                        icon: Icons.copy_rounded,
                        label: 'Copy',
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(
                              text: live.frequencyMhz.toStringAsFixed(6),
                            ),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Frequency copied')),
                            );
                          }
                        },
                      ),
                      OutlinedButton.icon(
                        onPressed: () => controller.toggleFavorite(live),
                        style: live.isFavorite
                            ? OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.amber,
                                side: BorderSide(
                                  color: AppTheme.amber.withValues(alpha: 0.6),
                                ),
                              )
                            : null,
                        icon: Icon(
                          live.isFavorite
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                        ),
                        label: Text(live.isFavorite ? 'Favorited' : 'Favorite'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const PresetsPage(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.ios_share_rounded),
                        label: const Text('Presets'),
                      ),
                    ],
                  ),
                  if (RepeaterInfo.isRepeater(live)) ...[
                    const SectionLabel('Repeater'),
                    _RepeaterSummary(record: live),
                  ],
                  const SectionLabel('Channel details'),
                  _DetailCard(
                    rows: [
                      ('Input / offset', _offset(live), true),
                      ('Tone / NAC / CC', _toneText(live), true),
                      ('Callsign', live.callsign ?? '—', true),
                      ('Licensee', live.licensee ?? '—', false),
                      ('Agency', live.agency ?? '—', false),
                      ('County FIPS', live.countyFips, true),
                      (
                        'Location',
                        live.hasLocation
                            ? '${live.latitude!.toStringAsFixed(5)}, ${live.longitude!.toStringAsFixed(5)}'
                            : '—',
                        true,
                      ),
                      (
                        'ERP',
                        live.erpWatts == null
                            ? '—'
                            : '${live.erpWatts!.toStringAsFixed(1)} W',
                        true,
                      ),
                      (
                        'HAAT',
                        live.haatMeters == null
                            ? '—'
                            : '${live.haatMeters!.toStringAsFixed(0)} m',
                        true,
                      ),
                      (
                        'Source / pack',
                        '${live.source ?? '—'} / ${live.packId ?? '—'}',
                        false,
                      ),
                      if (live.notes != null) ('Notes', live.notes!, false),
                    ],
                  ),
                  const SectionLabel('Estimated range'),
                  _DetailCard(
                    leading: range == null
                        ? null
                        : Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _RangeBars(range: range),
                          ),
                    rows: [
                      if (range == null) ('', '', false),
                      if (range != null) ...[
                        ('Model', range.model, false),
                        ('Radio horizon', formatKm(range.radioHorizonKm), true),
                        ('Strong', formatKm(range.strongKm), true),
                        ('Reliable', formatKm(range.reliableKm), true),
                        ('Fringe', formatKm(range.fringeKm), true),
                        if (range.isRepeater)
                          (
                            'Repeater reach',
                            range.talkInLimited
                                ? 'Two-way (talk-in limited for ${controller.receiver.label.toLowerCase()})'
                                : 'Two-way (balanced for ${controller.receiver.label.toLowerCase()})',
                            false,
                          ),
                      ],
                      if (link != null) ...[
                        ('Distance', formatKm(link.distanceKm), true),
                        ('Bearing', formatBearing(link.bearingDeg), true),
                        (
                          'Rx power',
                          '${link.receivedPowerDbm.toStringAsFixed(1)} dBm',
                          true,
                        ),
                        ('Reception', _reception(link.reception), false),
                      ],
                    ],
                    emptyMessage: range == null
                        ? (live.hasLocation
                              ? 'No estimate below 30 MHz. AM, CB and HF signals travel by ground wave and skip.'
                              : 'No estimate: this channel has no fixed transmitter location.')
                        : null,
                  ),
                  if (range != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                      child: Text(
                        _estimateFootnote(live, range),
                        key: const ValueKey('detail-range-footnote'),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  String _estimateFootnote(FrequencyRecord live, RangeEstimate range) {
    final parts = <String>[
      'How this is estimated: ${range.model} with a 4/3-earth radio horizon.',
    ];
    if (range.terrainEstimatedHaat) {
      parts.add('Height above terrain estimated from USGS elevation.');
    }
    if (range.usedDefaultErp || range.usedDefaultHaat) {
      final assumed = <String>[
        if (range.usedDefaultErp)
          '${live.effectiveErpWatts.toStringAsFixed(0)} W ERP',
        if (range.usedDefaultHaat)
          '${live.effectiveHaat.toStringAsFixed(0)} m HAAT',
      ].join(' and ');
      parts.add('Missing transmitter specs assume $assumed.');
    }
    if (range.isRepeater) {
      parts.add(
        'Repeater circles are capped to two-way talk-in reach for your selected radio.',
      );
    }
    parts.add(
      'Estimates only; local hills, ridges, and buildings between you and the site are not modeled.',
    );
    return parts.join(' ');
  }

  // Give tags over the glass a nearly opaque background without changing layout.
  Widget _backedTag(Widget tag) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppTheme.surface.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(99),
    ),
    child: tag,
  );

  String _toneText(FrequencyRecord live) {
    final tones = RepeaterTones.of(live);
    final parts = <String>[
      if (tones.cardLabel != null) tones.cardLabel!,
      if (live.nac != null) 'NAC ${live.nac}',
      if (live.colorCode != null) 'CC ${live.colorCode}',
    ];
    if (tones.access.isNotEmpty && tones.hasTone) {
      parts.addAll(tones.access.map((c) => c.label));
    }
    return parts.isEmpty ? '' : parts.join(' · ');
  }

  String _offset(FrequencyRecord live) {
    if (live.inputFrequencyHz == null && live.offsetHz == null) {
      return 'Simplex / RX only';
    }
    final input = live.inputFrequencyHz == null
        ? ''
        : '${formatMhz(live.inputFrequencyHz!)} MHz';
    final offset = live.offsetHz == null
        ? ''
        : ' (${(live.offsetHz! / 1e6).toStringAsFixed(3)} MHz)';
    return '$input$offset';
  }

  String _reception(ReceptionClass value) => switch (value) {
    ReceptionClass.strong => 'Strong',
    ReceptionClass.reliable => 'Reliable',
    ReceptionClass.fringe => 'Fringe',
    ReceptionClass.none => 'Unlikely',
  };
}

/// Clear repeater breakdown: output, input, offset, PL/CTCSS/DCS tones,
/// access codes, mode, callsign, location, status and source.
class _RepeaterSummary extends StatelessWidget {
  const _RepeaterSummary({required this.record});

  final FrequencyRecord record;

  @override
  Widget build(BuildContext context) {
    final tones = RepeaterTones.of(record);
    final offset = RepeaterInfo.offsetHz(record);
    final hearham = record.source == 'HearHam';
    final node = hearham && (record.notes ?? '').startsWith('Node');
    String mhz(double hz) => '${formatMhz(hz)} MHz';
    final input = record.inputFrequencyHz;
    final rows = <(String, String, bool)>[
      ('Output (listen)', mhz(record.frequencyHz), true),
      (
        'Input (transmit)',
        input == null || (input - record.frequencyHz).abs() < 1
            ? 'Simplex (same as output)'
            : mhz(input),
        true,
      ),
      (
        'Offset',
        offset == null || offset.abs() < 1
            ? 'Simplex'
            : '${offset > 0 ? '+' : '\u2212'}${(offset.abs() / 1e6).toStringAsFixed(3)} MHz',
        true,
      ),
      (
        'PL / tone (repeater transmits)',
        tones.encode.isEmpty ? 'None listed' : tones.describe(tones.encode),
        true,
      ),
      (
        'PL / tone (repeater listens)',
        tones.decode.isEmpty
            ? (tones.encode.isEmpty
                  ? 'None listed'
                  : 'Same as transmitted tone (not listed separately)')
            : tones.describe(tones.decode),
        true,
      ),
      if (tones.access.isNotEmpty ||
          record.colorCode != null ||
          record.nac != null)
        (
          'Access code',
          [
            ...tones.access.map((c) => c.label),
            if (record.colorCode != null) 'CC ${record.colorCode}',
            if (record.nac != null) 'NAC ${record.nac}',
          ].join(' · '),
          true,
        ),
      ('Mode', record.mode, true),
      ('Callsign', record.callsign ?? '—', true),
      (
        'Location',
        [
          if (record.city != null && record.city!.isNotEmpty) record.city!,
          record.placeName,
        ].join(' · '),
        false,
      ),
      ('Type', node ? 'Node / simplex' : 'Repeater', false),
      if (hearham)
        (
          'Status',
          'Operational (HearHam lists operational repeaters only)',
          false,
        ),
      (
        'Source',
        hearham ? 'HearHam.com repeater directory' : (record.source ?? '—'),
        false,
      ),
    ];
    return _DetailCard(rows: rows);
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.rows, this.leading, this.emptyMessage});

  final List<(String, String, bool)> rows;
  final Widget? leading;
  final String? emptyMessage;

  @override
  Widget build(BuildContext context) {
    final visible = rows.where((r) => r.$1.isNotEmpty).toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?leading,
          if (emptyMessage != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                emptyMessage!,
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            ),
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0) const Divider(),
            _kv(visible[i].$1, visible[i].$2, visible[i].$3),
          ],
        ],
      ),
    );
  }

  Widget _kv(String key, String value, bool mono) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              key,
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13.5),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: Text(
              value.isEmpty ? '—' : value,
              textAlign: TextAlign.right,
              style: mono
                  ? AppTheme.mono(size: 13.5, weight: FontWeight.w500)
                  : const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// Visual strong / reliable / fringe bars scaled to the fringe distance.
class _RangeBars extends StatelessWidget {
  const _RangeBars({required this.range});

  final RangeEstimate range;

  @override
  Widget build(BuildContext context) {
    final maxKm = range.fringeKm <= 0 ? 1.0 : range.fringeKm;
    Widget bar(String label, double km, Color color) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: Container(
                height: 8,
                color: AppTheme.track,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: (km / maxKm).clamp(0.02, 1.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [color.withValues(alpha: 0.55), color],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 70,
            child: Text(
              formatKm(km),
              textAlign: TextAlign.right,
              style: AppTheme.mono(size: 12, weight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
    return Column(
      children: [
        bar('Strong', range.strongKm, AppTheme.teal),
        bar('Reliable', range.reliableKm, AppTheme.cyan),
        bar('Fringe', range.fringeKm, AppTheme.violet),
      ],
    );
  }
}
