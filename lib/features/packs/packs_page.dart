import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_controller.dart';
import '../../core/formatters.dart';
import '../../core/network/connectivity_probe.dart';
import '../../widgets/metered_download_dialog.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/pack_info.dart';
import '../../widgets/ui_kit.dart';

class PacksPage extends StatefulWidget {
  const PacksPage({super.key});

  @override
  State<PacksPage> createState() => _PacksPageState();
}

class _PacksPageState extends State<PacksPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final grouped = <String, List<PackInfo>>{};
    for (final pack in controller.packs) {
      grouped.putIfAbsent(pack.stateCode, () => []).add(pack);
    }
    final states = grouped.values.toList();
    final q = _query.trim().toLowerCase();
    final matches = q.isEmpty
        ? const <PackInfo>[]
        : controller.packs
              .where(
                (p) => p.isCounty
                    ? matchesWords(
                        '${p.countyName}, ${p.stateCode} ${p.stateName}',
                        q,
                      )
                    : matchesWords(p.stateName, q),
              )
              .toList();
    final noMatches = q.isNotEmpty && matches.isEmpty;
    return Scaffold(
      appBar: const WaveAppBar(title: 'Offline Packs', showLogo: true),
      body: ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount:
            1 + (noMatches ? 1 : (q.isEmpty ? states.length : matches.length)),
        itemBuilder: (context, i) {
          if (i == 0) return _header(context, controller, states.length);
          if (noMatches) {
            return Padding(
              padding: const EdgeInsets.only(top: 24),
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'No packs match',
                message:
                    'Nothing found for "$_query". Try a county or state name.',
              ),
            );
          }
          if (q.isNotEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: _PackCard(
                child: _PackTile(
                  key: ValueKey(matches[i - 1].packId),
                  pack: matches[i - 1],
                  showState: true,
                ),
              ),
            );
          }
          final packs = states[i - 1];
          final state = packs.first;
          final counties = packs.where((p) => p.isCounty).length;
          final installed = packs
              .where((p) => p.isCounty && p.status == PackStatus.installed)
              .length;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: _PackCard(
              child: Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: PageStorageKey(state.packId),
                  tilePadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  leading: _StateBadge(code: state.stateCode),
                  title: Text(
                    state.stateName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 2),
                      Text(
                        '$installed of $counties counties · ${formatCount(state.recordCount)} channels${(installed == 0 && state.actualBytes + state.tileBytes <= 0) ? '\n' : ' · '}'
                        '${installed == 0 && state.actualBytes + state.tileBytes <= 0 ? _notDownloadedLabel(controller, state.stateCode) : formatBytes(state.actualBytes + state.tileBytes)}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      GradientProgressBar(
                        value: counties == 0 ? 0 : installed / counties,
                        height: 4,
                      ),
                    ],
                  ),
                  children: [
                    const Divider(),
                    for (final pack in packs)
                      _PackTile(key: ValueKey(pack.packId), pack: pack),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _header(
    BuildContext context,
    AppController controller,
    int stateCount,
  ) {
    final storage = controller.storage;
    final countyTotal = controller.services.counties.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (storage != null)
          GlowCard(
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        gradient: AppTheme.accentGradientSoft,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        Icons.storage_rounded,
                        size: 20,
                        color: AppTheme.teal,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Storage',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      formatBytes(
                        storage.databaseBytes +
                            storage.tileBytes +
                            storage.exportBytes,
                      ),
                      style: AppTheme.mono(size: 14, color: AppTheme.teal),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${formatCount(storage.installedPacks)} of ${formatCount(countyTotal)} counties saved',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ),
                    Text(
                      countyTotal == 0
                          ? ''
                          : '${(storage.installedPacks * 100 / countyTotal).toStringAsFixed(storage.installedPacks == 0 ? 0 : 1)}%',
                      style: AppTheme.mono(
                        size: 12,
                        weight: FontWeight.w500,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                GradientProgressBar(
                  value: countyTotal == 0
                      ? 0
                      : storage.installedPacks / countyTotal,
                  height: 8,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _StatPill(
                      icon: Icons.graphic_eq_rounded,
                      label: '${formatCount(storage.frequencyCount)} channels',
                    ),
                    _StatPill(
                      icon: Icons.dns_rounded,
                      label: 'Database ${formatBytes(storage.databaseBytes)}',
                    ),
                    _StatPill(
                      icon: Icons.map_outlined,
                      label: 'Saved map ${formatBytes(storage.tileBytes)}',
                    ),
                    if (storage.exportBytes > 0)
                      _StatPill(
                        icon: Icons.ios_share_rounded,
                        label: 'Exports ${formatBytes(storage.exportBytes)}',
                      ),
                  ],
                ),
                if (controller.deferredStates.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const ValueKey('packs-deferred-banner'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.amber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.amber.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      'Waiting for Wi-Fi: ${(controller.deferredStates.toList()..sort()).join(', ')}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                ],
                if (storage.tileBytes > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: controller.clearMapTiles,
                      icon: const Icon(Icons.layers_clear_rounded, size: 18),
                      label: const Text('Clear saved map'),
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: TextField(
            decoration: InputDecoration(
              prefixIcon: Icon(Icons.search_rounded, color: AppTheme.cyan),
              hintText: 'Find a state or county',
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
      ],
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.hairline,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: AppTheme.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppTheme.textSecondary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: AppTheme.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _StateBadge extends StatelessWidget {
  const _StateBadge({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: AppTheme.accentGradientSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.cyan.withValues(alpha: 0.25)),
      ),
      child: Text(
        code,
        style: AppTheme.mono(
          size: 13,
          weight: FontWeight.w700,
          color: AppTheme.teal,
        ),
      ),
    );
  }
}

class _PackCard extends StatelessWidget {
  const _PackCard({required this.child});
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

String _notDownloadedLabel(AppController controller, String stateCode) {
  final manifestBytes =
      controller
          .services
          .downloader
          .lastManifest
          ?.states[stateCode.toUpperCase()]
          ?.size ??
      0;
  if (manifestBytes > 0) {
    return 'Not downloaded · ${formatBytes(manifestBytes)} download';
  }
  final estimate =
      controller.services.index.stateByCode(stateCode)?.downloadBytes ?? 0;
  return estimate > 0
      ? 'Not downloaded · ~${formatBytes(estimate)}'
      : 'Not downloaded';
}

class _PackTile extends StatelessWidget {
  const _PackTile({super.key, required this.pack, this.showState = false});
  final PackInfo pack;
  final bool showState;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final installed = pack.status == PackStatus.installed;
    final busy = pack.status == PackStatus.downloading;
    final name = pack.isCounty
        ? (showState
              ? '${pack.countyName}, ${pack.stateCode}'
              : pack.countyName!)
        : (showState ? '${pack.stateName} (whole state)' : 'Whole state');
    final parts = [
      '${formatCount(pack.recordCount)} channels',
      switch (pack.status) {
        PackStatus.installed =>
          pack.actualBytes > 0 ? formatBytes(pack.actualBytes) : 'Saved',
        PackStatus.downloading => 'Saving ${(pack.progress * 100).round()}%',
        PackStatus.paused => 'Paused',
        PackStatus.error => 'Failed: ${pack.error ?? 'unknown error'}',
        _ =>
          pack.isCounty || pack.actualBytes == 0
              ? () {
                  if (!pack.isCounty) {
                    return _notDownloadedLabel(controller, pack.stateCode);
                  }
                  return pack.estimatedBytes > 0
                      ? 'Not saved · ~${formatBytes(pack.estimatedBytes)} on device'
                      : 'Not saved';
                }()
              : 'Partly saved',
      },
      if (pack.tileBytes > 0) 'map ${formatBytes(pack.tileBytes)}',
      if (installed && pack.error != null) pack.error!,
    ];
    final statusColor = switch (pack.status) {
      PackStatus.installed => AppTheme.teal,
      PackStatus.downloading => AppTheme.cyan,
      PackStatus.paused => AppTheme.amber,
      PackStatus.error => AppTheme.danger,
      _ => AppTheme.textMuted,
    };
    final statusIcon = switch (pack.status) {
      PackStatus.installed => Icons.offline_pin_rounded,
      PackStatus.downloading => Icons.downloading_rounded,
      PackStatus.paused => Icons.pause_circle_outline_rounded,
      PackStatus.error => Icons.error_outline_rounded,
      _ => pack.isCounty ? Icons.location_on_outlined : Icons.public_rounded,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.only(left: 14, right: 6),
          leading: showState && !pack.isCounty
              ? _StateBadge(code: pack.stateCode)
              : Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(statusIcon, size: 20, color: statusColor),
                ),
          title: Text(
            name,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
          subtitle: Text(
            parts.join(' · '),
            style: TextStyle(
              fontSize: 12.5,
              color: pack.status == PackStatus.error
                  ? AppTheme.danger
                  : AppTheme.textSecondary,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                IconButton(
                  tooltip: 'Pause',
                  icon: const Icon(Icons.pause_rounded),
                  onPressed: () => controller.pausePack(pack.packId),
                )
              else if (!installed)
                IconButton(
                  tooltip: 'Save for offline',
                  icon: Icon(Icons.download_rounded, color: AppTheme.cyan),
                  onPressed: () => _handleInstall(context, controller, name),
                )
              else
                IconButton(
                  tooltip: pack.tileBytes > 0
                      ? 'Update saved map'
                      : 'Save map for offline',
                  icon: Icon(
                    pack.tileBytes > 0 ? Icons.map_rounded : Icons.map_outlined,
                    color: pack.tileBytes > 0 ? AppTheme.accent : null,
                  ),
                  onPressed: controller.strictOffline
                      ? null
                      : () => controller.installPack(pack.packId),
                ),
              if (!busy &&
                  (installed || (!pack.isCounty && pack.actualBytes > 0)))
                IconButton(
                  tooltip: 'Remove from device',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _confirmDelete(context, controller, name),
                ),
            ],
          ),
        ),
        if (busy)
          Padding(
            padding: const EdgeInsets.fromLTRB(64, 0, 16, 10),
            child: GradientProgressBar(value: pack.progress, height: 4),
          ),
      ],
    );
  }

  Future<void> _handleInstall(
    BuildContext context,
    AppController controller,
    String name,
  ) async {
    final dlBytes =
        controller.services.index.stateByCode(pack.stateCode)?.downloadBytes ??
        0;
    final cached = await controller.services.downloader.readCachedState(
      pack.stateCode,
    );
    if (!context.mounted) return;
    if (cached == null && dlBytes > 0 && !controller.strictOffline) {
      final status = await controller.checkNetworkStatus();
      if (!context.mounted) return;
      if (CatalogDownloadPolicy.needsMeteredWarning(
        downloadBytes: dlBytes,
        status: status,
      )) {
        final choice = await showMeteredDownloadDialog(
          context,
          downloadBytes: dlBytes,
          status: status,
          itemLabel: name,
        );
        if (!context.mounted) return;
        if (choice == MeteredDownloadChoice.cancel || choice == null) return;
        if (choice == MeteredDownloadChoice.deferToWifi) {
          await controller.deferStatesToWifi([pack.stateCode]);
          return;
        }
      }
    }
    await controller.installPack(pack.packId);
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AppController controller,
    String name,
  ) async {
    final favs = pack.isCounty
        ? 0
        : controller.services.db.favoriteCountInState(pack.stateCode);
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Remove $name?'),
        content: Text(
          favs > 0
              ? 'Your $favs favorited ${favs == 1 ? 'channel' : 'channels'} in ${pack.stateName} will be kept. You can download this state again anytime.'
              : 'You can download this state again anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await controller.deletePack(
        pack.packId,
        preserveFavorites: !pack.isCounty,
      );
    }
  }
}
