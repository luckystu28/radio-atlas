import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../data/presets/preset_models.dart';
import '../../widgets/ui_kit.dart';

class PresetsPage extends StatefulWidget {
  const PresetsPage({super.key});

  @override
  State<PresetsPage> createState() => _PresetsPageState();
}

class _PresetsPageState extends State<PresetsPage> {
  String? _status;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final options = controller.presetOptions;
    final preview = controller.lastPreset;
    return Scaffold(
      appBar: const WaveAppBar(title: 'Radio Presets'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 28),
        children: [
          const SectionLabel('What to export', padding: EdgeInsets.fromLTRB(8, 8, 8, 8)),
          _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<PresetSourceKind>(
                  key: ValueKey(controller.presetSource),
                  initialValue: controller.presetSource,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Source'),
                  items: const [
                    DropdownMenuItem(value: PresetSourceKind.currentFilter, child: Text('Current search filter')),
                    DropdownMenuItem(value: PresetSourceKind.state, child: Text('Selected state / filter')),
                    DropdownMenuItem(value: PresetSourceKind.county, child: Text('Selected county / filter')),
                    DropdownMenuItem(value: PresetSourceKind.receivable, child: Text('Receivable from my location')),
                    DropdownMenuItem(value: PresetSourceKind.favorites, child: Text('Favorites')),
                    DropdownMenuItem(value: PresetSourceKind.repeaters, child: Text('Repeaters')),
                    DropdownMenuItem(value: PresetSourceKind.mapSelection, child: Text('Map / range selection')),
                  ],
                  onChanged: (value) {
                    if (value != null) controller.updatePresetSource(value);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<PresetFormat>(
                  key: ValueKey(options.format),
                  initialValue: options.format,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Target format'),
                  items: PresetFormat.values
                      .map((format) => DropdownMenuItem(value: format, child: Text(format.label)))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      controller.updatePresetOptions(options.copyWith(format: value));
                    }
                  },
                ),
                const SizedBox(height: 14),
                Text(
                  'RADIO PRESETS',
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final radio in RadioProfile.all)
                      ActionChip(
                        avatar: Icon(
                          radio.format == options.format ? Icons.check_rounded : Icons.radio_rounded,
                          size: 16,
                          color: radio.format == options.format ? AppTheme.teal : AppTheme.textSecondary,
                        ),
                        label: Text(radio.label),
                        onPressed: () {
                          controller.updatePresetOptions(
                            options.copyWith(
                              format: radio.format,
                              maxChannels: radio.maxChannels,
                              nameLength: radio.defaultNameLength,
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SectionLabel('Channels', padding: EdgeInsets.fromLTRB(8, 20, 8, 8)),
          _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final fields = [
                      TextFormField(
                        initialValue: '${options.startChannel}',
                        decoration: const InputDecoration(labelText: 'Start ch.'),
                        keyboardType: TextInputType.number,
                        onChanged: (value) {
                          final parsed = int.tryParse(value);
                          if (parsed != null) {
                            controller.updatePresetOptions(options.copyWith(startChannel: parsed));
                          }
                        },
                      ),
                      TextFormField(
                        initialValue: '${options.maxChannels}',
                        decoration: const InputDecoration(labelText: 'Max ch.'),
                        keyboardType: TextInputType.number,
                        onChanged: (value) {
                          final parsed = int.tryParse(value);
                          if (parsed != null) {
                            controller.updatePresetOptions(options.copyWith(maxChannels: parsed));
                          }
                        },
                      ),
                      TextFormField(
                        initialValue: '${options.nameLength}',
                        decoration: const InputDecoration(labelText: 'Name len.'),
                        keyboardType: TextInputType.number,
                        onChanged: (value) {
                          final parsed = int.tryParse(value);
                          if (parsed != null) {
                            controller.updatePresetOptions(
                              options.copyWith(nameLength: parsed.clamp(6, 16)),
                            );
                          }
                        },
                      ),
                    ];
                    final stacked = constraints.maxWidth < 330 ||
                        MediaQuery.textScalerOf(context).scale(14) > 19;
                    if (stacked) {
                      return Column(
                        children: [
                          for (var i = 0; i < fields.length; i++) ...[
                            if (i > 0) const SizedBox(height: 10),
                            fields[i],
                          ],
                        ],
                      );
                    }
                    return Row(
                      children: [
                        for (var i = 0; i < fields.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(child: fields[i]),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<PresetBandFilter>(
                  key: ValueKey(options.bandFilter),
                  initialValue: options.bandFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Band filter'),
                  items: const [
                    DropdownMenuItem(value: PresetBandFilter.all, child: Text('All bands')),
                    DropdownMenuItem(value: PresetBandFilter.dualBandHt, child: Text('VHF/UHF dual-band HT')),
                    DropdownMenuItem(value: PresetBandFilter.vhfOnly, child: Text('VHF only')),
                    DropdownMenuItem(value: PresetBandFilter.uhfOnly, child: Text('UHF only')),
                    DropdownMenuItem(value: PresetBandFilter.ham, child: Text('Ham 2 m / 70 cm')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      controller.updatePresetOptions(options.copyWith(bandFilter: value));
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<PresetSort>(
                  key: ValueKey(options.sort),
                  initialValue: options.sort,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Sort'),
                  items: const [
                    DropdownMenuItem(value: PresetSort.frequency, child: Text('Frequency')),
                    DropdownMenuItem(value: PresetSort.serviceType, child: Text('Service type')),
                    DropdownMenuItem(value: PresetSort.distance, child: Text('Distance')),
                    DropdownMenuItem(value: PresetSort.signal, child: Text('Estimated signal')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      controller.updatePresetOptions(options.copyWith(sort: value));
                    }
                  },
                ),
              ],
            ),
          ),
          const SectionLabel('Filters', padding: EdgeInsets.fromLTRB(8, 20, 8, 8)),
          _Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Exclude trunked channels'),
                  value: options.excludeTrunked,
                  onChanged: (v) => controller.updatePresetOptions(options.copyWith(excludeTrunked: v)),
                ),
                SwitchListTile(
                  title: const Text('Exclude encrypted channels'),
                  value: options.excludeEncrypted,
                  onChanged: (v) => controller.updatePresetOptions(options.copyWith(excludeEncrypted: v)),
                ),
                SwitchListTile(
                  title: const Text('Exclude out-of-band channels'),
                  value: options.excludeOutOfBand,
                  onChanged: (v) => controller.updatePresetOptions(options.copyWith(excludeOutOfBand: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          GradientButton(
            expand: true,
            icon: Icons.auto_awesome_rounded,
            label: 'Generate preview',
            onPressed: () {
              controller.generatePreset();
              setState(() => _status = 'Preview updated');
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.copy_rounded, size: 18),
                onPressed: preview == null
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: preview.contents));
                        if (!mounted) return;
                        setState(() => _status = 'Copied ${preview.filename} to clipboard');
                      },
                label: const Text('Copy'),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.save_alt_rounded, size: 18),
                onPressed: preview == null
                    ? null
                    : () async {
                        final path = await controller.savePresetLocally();
                        if (!mounted) return;
                        setState(() => _status = 'Saved $path');
                      },
                label: const Text('Save locally'),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                onPressed: preview == null
                    ? null
                    : () async {
                        try {
                          final uri = await FilePicker.saveFile(
                            fileName: preview.filename,
                            bytes: Uint8List.fromList(utf8.encode(preview.contents)),
                            mimeType: preview.mimeType,
                          );
                          if (!mounted) return;
                          setState(() => _status = uri == null ? 'Save cancelled' : 'Exported $uri');
                        } catch (e) {
                          if (!mounted) return;
                          final message = 'Could not export ${preview.filename}: $e';
                          setState(() => _status = message);
                        }
                      },
                label: const Text('Export / share'),
              ),
            ],
          ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 10, left: 4),
              child: Text(_status!, style: TextStyle(color: AppTheme.textSecondary)),
            ),
          if (preview != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ServiceChip(
                    label: '${preview.rows.length} channels · skipped ${preview.skipped}',
                    color: AppTheme.teal,
                    icon: Icons.checklist_rounded,
                  ),
                  ServiceChip(label: preview.filename, color: AppTheme.violet, icon: Icons.description_outlined),
                ],
              ),
            ),
          if (preview != null) ...[
            const SectionLabel('Preview', padding: EdgeInsets.fromLTRB(8, 20, 8, 8)),
            _Panel(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${preview.rows.length} channels · skipped ${preview.skipped}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            preview.filename,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.mono(size: 11.5, weight: FontWeight.w500, color: AppTheme.teal),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ...preview.warnings.map(
                    (w) => Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.warning_amber_rounded, size: 16, color: AppTheme.amber),
                          const SizedBox(width: 6),
                          Expanded(child: Text(w, style: TextStyle(color: AppTheme.amber, fontSize: 12.5))),
                        ],
                      ),
                    ),
                  ),
                  const Divider(),
                  if (preview.rows.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'No channels in this selection.',
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    ),
                  ...preview.rows.take(40).map(
                        (row) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 38,
                                child: Text(
                                  '${row.channel}',
                                  style: AppTheme.mono(size: 12.5, weight: FontWeight.w500, color: AppTheme.textMuted),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w600)),
                                    Text(
                                      '${row.mode} · ${row.detail}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                row.frequencyMhz.toString(),
                                style: AppTheme.mono(size: 13, color: AppTheme.teal),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding = const EdgeInsets.all(14)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        side: BorderSide(color: AppTheme.hairline),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}
