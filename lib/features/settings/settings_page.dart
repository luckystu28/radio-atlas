import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../app_controller.dart';
import '../../core/font_licenses.dart';
import '../../core/formatters.dart';
import '../../core/network/connectivity_probe.dart';
import '../../core/theme/app_theme.dart';
import '../../data/catalog/catalog_seeder.dart';
import '../../data/importers/text_encoding.dart';
import '../../widgets/catalog_auto_update_choice.dart';
import '../../widgets/metered_download_dialog.dart';
import '../../widgets/ui_kit.dart';
import '../../widgets/wave_background.dart';
import '../legal/terms.dart';
import '../presets/presets_page.dart';
import 'appearance_section.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final Future<PackageInfo?> _packageInfo = _loadPackageInfo();
  String? _status;
  bool _failed = false;

  static Future<PackageInfo?> _loadPackageInfo() async {
    try {
      return await PackageInfo.fromPlatform();
    } catch (_) {
      return null;
    }
  }

  Future<void> _checkCatalogNow(AppController controller) async {
    if (controller.strictOffline) {
      await controller.checkCatalogUpdate(manual: true);
      return;
    }
    final status = await controller.checkNetworkStatus();
    if (!mounted) return;
    if (!status.isOnline) {
      setState(() {
        _failed = true;
        _status = 'No internet connection for catalog update check.';
      });
      return;
    }
    final pending = await controller.inspectCatalogUpdate();
    if (!mounted) return;
    if (pending == null) {
      await controller.checkCatalogUpdate(manual: true);
      return;
    }
    if (pending.isUpToDate) {
      await controller.checkCatalogUpdate(
        manual: true,
        prefetchedManifest: pending.manifest,
      );
      return;
    }
    if (CatalogDownloadPolicy.needsMeteredWarning(
      downloadBytes: pending.downloadBytes,
      status: status,
    )) {
      final choice = await showMeteredDownloadDialog(
        context,
        downloadBytes: pending.downloadBytes,
        status: status,
        itemLabel: 'catalog update (${pending.manifest.version})',
      );
      if (!mounted) return;
      if (choice == MeteredDownloadChoice.cancel || choice == null) return;
      if (choice == MeteredDownloadChoice.deferToWifi) {
        await controller.deferCatalogUpdateToWifi();
        setState(() {
          _failed = false;
          _status =
              'Catalog update (${formatBytes(pending.downloadBytes)}) deferred until Wi-Fi is available.';
        });
        return;
      }
    }
    await controller.checkCatalogUpdate(
      manual: true,
      prefetchedManifest: pending.manifest,
    );
  }

  Future<void> _import() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['csv', 'json', 'sqlite', 'db', 'txt'],
    );
    if (file == null) return;
    if (!mounted) return;
    final controller = context.read<AppController>();
    try {
      final name = file.name;
      final path = file.path;
      late final int inserted;
      if (name.toLowerCase().endsWith('.sqlite') ||
          name.toLowerCase().endsWith('.db')) {
        if (path == null) {
          throw const FormatException('SQLite import needs a local file path');
        }
        inserted = await controller.importSqlite(path);
      } else {
        final bytes = path != null
            ? await File(path).readAsBytes()
            : await file.readAsBytes();
        inserted = await controller.importText(
          decodeImportedText(bytes),
          filename: name,
        );
      }
      if (!mounted) return;
      setState(() {
        _failed = false;
        _status = 'Imported $inserted records from $name';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _status = 'Import failed: $e';
      });
    }
  }

  static const _sources = <(IconData, String, String, List<String>)>[
    (
      Icons.badge_outlined,
      'FCC licence database (ULS)',
      'Public safety, business, aviation and marine stations',
      ['https://www.fcc.gov/uls'],
    ),
    (
      Icons.radio_outlined,
      'FCC FM and AM queries',
      'Licensed broadcast stations, translators and low-power FM',
      [
        'https://transition.fcc.gov/fcc-bin/fmq',
        'https://transition.fcc.gov/fcc-bin/amq',
      ],
    ),
    (
      Icons.thunderstorm_outlined,
      'NOAA/NWS',
      'Weather Radio transmitters and the counties each one serves',
      ['https://www.weather.gov/nwr/'],
    ),
    (
      Icons.flight_outlined,
      'OurAirports',
      'Airport, tower, ATIS and beacon frequencies (public domain)',
      ['https://ourairports.com/data/'],
    ),
    (
      Icons.cell_tower_outlined,
      'HearHam.com',
      'Community-run list of ham repeaters and nodes',
      ['https://hearham.com/repeaters'],
    ),
    (
      Icons.shield_outlined,
      'FCC Part 95',
      'FRS, GMRS, MURS and CB channels',
      ['https://www.ecfr.gov/current/title-47/chapter-I/subchapter-D/part-95'],
    ),
    (
      Icons.hub_outlined,
      'CISA',
      'Public safety interoperability channels from the National Interoperability Field Operations Guide (NIFOG)',
      ['https://www.cisa.gov/'],
    ),
    (
      Icons.sailing_outlined,
      'US Coast Guard',
      'US marine VHF channels from the US Coast Guard Navigation Center (NAVCEN)',
      ['https://www.navcen.uscg.gov/us-vhf-channel-information'],
    ),
    (
      Icons.map_outlined,
      'US Census Bureau',
      'States and counties',
      ['https://www.census.gov/'],
    ),
    (
      Icons.terrain_outlined,
      'USGS',
      'USGS The National Map topographic maps',
      ['https://www.usgs.gov/'],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final dataDate = CatalogSeeder.dataDate(
      controller.services.db,
      controller.services.index.version,
    );
    return Scaffold(
      appBar: const WaveAppBar(title: 'Import & Settings', showLogo: true),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
        children: [
          _Group(
            child: SwitchListTile(
              secondary: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color:
                      (controller.strictOffline
                              ? AppTheme.amber
                              : AppTheme.teal)
                          .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  controller.strictOffline
                      ? Icons.cloud_off_rounded
                      : Icons.cloud_queue_rounded,
                  color: controller.strictOffline
                      ? AppTheme.amber
                      : AppTheme.teal,
                ),
              ),
              title: const Text(
                'Strict Offline Mode (Zero API Calls)',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                'Blocks map tiles, pack tile downloads, and every outbound HTTP request.',
                style: TextStyle(color: AppTheme.textSecondary),
              ),
              value: controller.strictOffline,
              onChanged: controller.setStrictOffline,
            ),
          ),
          const SectionLabel(
            'Appearance',
            padding: EdgeInsets.fromLTRB(8, 20, 8, 8),
          ),
          const AppearanceSection(),
          const SizedBox(height: AppTheme.sectionGap + 4),
          _Group(
            child: SwitchListTile(
              key: const ValueKey('remember-last-view'),
              secondary: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppTheme.teal.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.history_rounded, color: AppTheme.teal),
              ),
              title: const Text(
                'Remember last view and filters',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                'Reopen on the last tab with your filters, search and map position. Stored only on this device.',
                style: TextStyle(color: AppTheme.textSecondary),
              ),
              value: controller.rememberLastView,
              onChanged: controller.setRememberLastView,
            ),
          ),

          const SectionLabel(
            'Data & presets',
            padding: EdgeInsets.fromLTRB(8, 20, 8, 8),
          ),
          _Group(
            child: Column(
              children: [
                ListTile(
                  leading: _IconBadge(
                    icon: Icons.file_open_rounded,
                    color: AppTheme.cyan,
                  ),
                  title: const Text(
                    'Custom importer',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'CSV, JSON, CHIRP CSV, or SQLite frequency packs. RadioReference and FCC ULS columns auto-map.',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: GradientButton(
                      onPressed: _import,
                      label: 'Import',
                      icon: Icons.upload_file_rounded,
                    ),
                  ),
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Automatic catalog updates',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Updates only your downloaded states. Never downloads in the background on mobile data unless allowed.',
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      CatalogAutoUpdateChoice(
                        key: const ValueKey('settings-auto-update-mode'),
                        value: controller.autoUpdateMode,
                        onChanged: controller.setAutoUpdateMode,
                      ),
                    ],
                  ),
                ),
                ListTile(
                  key: const ValueKey('check-catalog-updates'),
                  leading: _IconBadge(
                    icon: Icons.cloud_sync_outlined,
                    color: AppTheme.cyan,
                    small: true,
                  ),
                  title: const Text(
                    'Check now',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    controller.catalogUpdateBusy
                        ? 'Checking…'
                        : controller.deferredCatalogUpdate
                        ? 'Update deferred until Wi-Fi is available'
                        : (controller.lastCatalogUpdate?.message ??
                              'Check for newer offline catalog updates now'),
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  trailing: controller.catalogUpdateBusy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.refresh_rounded, color: AppTheme.teal),
                  onTap: controller.catalogUpdateBusy
                      ? null
                      : () => _checkCatalogNow(controller),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: _IconBadge(
                    icon: Icons.tune_rounded,
                    color: AppTheme.violet,
                  ),
                  title: const Text(
                    'Radio preset generator',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'Export CHIRP, Uniden, Whistler, DMR, and SDR files offline.',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PresetsPage(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: (_failed ? AppTheme.danger : AppTheme.teal).withValues(
                    alpha: 0.12,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: (_failed ? AppTheme.danger : AppTheme.teal)
                        .withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _failed
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_outline_rounded,
                      color: _failed ? AppTheme.danger : AppTheme.teal,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_status!)),
                  ],
                ),
              ),
            ),
          const SectionLabel(
            'Built-in data',
            padding: EdgeInsets.fromLTRB(8, 20, 8, 8),
          ),
          _Group(
            child: Column(
              children: [
                for (var i = 0; i < _sources.length; i++) ...[
                  if (i > 0) const Divider(indent: 64),
                  ListTile(
                    leading: _IconBadge(
                      icon: _sources[i].$1,
                      color: AppTheme.textSecondary,
                      small: true,
                    ),
                    title: Text(
                      _sources[i].$2,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _sources[i].$3,
                          style: TextStyle(color: AppTheme.textSecondary),
                        ),
                        for (final url in _sources[i].$4)
                          Semantics(
                            link: true,
                            child: InkWell(
                              onTap: () => openExternalLink(
                                context,
                                title: _sources[i].$2,
                                url: url,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Text(
                                  url,
                                  style: TextStyle(
                                    color: AppTheme.teal,
                                    fontSize: 12.5,
                                    decoration: TextDecoration.underline,
                                    decorationColor: AppTheme.teal,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 4),
                      ],
                    ),
                  ),
                ],
                const Divider(indent: 64),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Text(
                    'Radio Atlas is an independent app and is not affiliated with, endorsed by, or representing any government agency or data provider.',
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const Divider(indent: 64),
                ListTile(
                  leading: _IconBadge(
                    icon: Icons.event_outlined,
                    color: AppTheme.textSecondary,
                    small: true,
                  ),
                  title: Text('Data date ${dataDate.label}'),
                  subtitle: Text(
                    dataDate.mixed
                        ? 'Downloaded states range from ${dataDate.oldest} to ${dataDate.newest}. '
                              'FCC licences do not list tones, talkgroups or encryption, so those are blank for licensed channels.'
                        : 'FCC licences do not list tones, talkgroups or encryption, so those are blank for licensed channels.',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          const SectionLabel(
            'About',
            padding: EdgeInsets.fromLTRB(8, 20, 8, 8),
          ),
          GlowCard(
            padding: EdgeInsets.zero,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg - 1),
              child: WaveGradientBackground(
                intensity: 0.8,
                waveAlignment: 0.8,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      const AppLogo(size: 64, glow: true),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Radio Atlas',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 2),
                            FutureBuilder<PackageInfo?>(
                              future: _packageInfo,
                              builder: (context, snapshot) {
                                final version = snapshot.data?.version ?? '';
                                final String label;
                                if (snapshot.connectionState !=
                                    ConnectionState.done) {
                                  label = '';
                                } else if (version.isEmpty) {
                                  label = 'Version unavailable';
                                } else {
                                  label = 'Version $version';
                                }
                                return Text(
                                  label,
                                  key: const ValueKey('settings-app-version'),
                                  style: AppTheme.mono(
                                    size: 12.5,
                                    color: AppTheme.teal,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Offline-first US radio frequency explorer with downloadable states, maps and estimated range.',
                              style: TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              gplNotice,
                              key: const ValueKey('settings-gpl-notice'),
                              style: TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _Group(
            child: Column(
              children: [
                ListTile(
                  key: const ValueKey('settings-terms'),
                  leading: _IconBadge(
                    icon: Icons.description_outlined,
                    color: AppTheme.textSecondary,
                    small: true,
                  ),
                  title: const Text('Terms of Use'),
                  subtitle: Text(
                    'Available offline',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openTerms(context),
                ),
                const Divider(indent: 64),
                ListTile(
                  key: const ValueKey('settings-privacy'),
                  leading: _IconBadge(
                    icon: Icons.privacy_tip_outlined,
                    color: AppTheme.textSecondary,
                    small: true,
                  ),
                  title: const Text('Privacy Policy'),
                  subtitle: Text(
                    Terms.privacyUrl,
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => openPrivacyPolicy(context),
                ),
                const Divider(indent: 64),
                ListTile(
                  key: const ValueKey('settings-licenses'),
                  leading: _IconBadge(
                    icon: Icons.article_outlined,
                    color: AppTheme.textSecondary,
                    small: true,
                  ),
                  title: const Text('Open-source licenses'),
                  subtitle: Text(
                    'Radio Atlas is licensed under GPL-3.0',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    registerFontLicenses();
                    final info = await _packageInfo;
                    if (!context.mounted) return;
                    showLicensePage(
                      context: context,
                      applicationName: 'Radio Atlas',
                      applicationVersion: info?.version,
                      applicationIcon: const Padding(
                        padding: EdgeInsets.all(8),
                        child: AppLogo(size: 64),
                      ),
                    );
                  },
                ),
                const Divider(indent: 64),
                ListTile(
                  key: const ValueKey('settings-source-code'),
                  leading: _IconBadge(
                    icon: Icons.code,
                    color: AppTheme.textSecondary,
                    small: true,
                  ),
                  title: const Text('Source code'),
                  subtitle: Text(
                    'github.com/luckystu28/radio-atlas',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => openExternalLink(
                    context,
                    title: 'Source code',
                    url: sourceCodeUrl,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        side: BorderSide(color: AppTheme.hairline),
      ),
      child: child,
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({
    required this.icon,
    required this.color,
    this.small = false,
  });
  final IconData icon;
  final Color color;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final size = small ? 34.0 : 40.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(small ? 10 : 12),
      ),
      child: Icon(icon, size: small ? 18 : 21, color: color),
    );
  }
}
