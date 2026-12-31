import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app_controller.dart';
import '../../core/formatters.dart';
import '../../core/network/connectivity_probe.dart';
import '../../core/network/network_gate.dart';
import '../../core/theme/app_theme.dart';
import '../../data/catalog/state_pack_downloader.dart';
import '../../widgets/metered_download_dialog.dart';
import '../../widgets/ui_kit.dart';

/// First-launch state picker shown on fresh installs when no state packs have
/// been downloaded yet. Bundled nationwide channels (US.bin) are already ready.
class FirstLaunchSetupPage extends StatefulWidget {
  const FirstLaunchSetupPage({super.key});

  @override
  State<FirstLaunchSetupPage> createState() => _FirstLaunchSetupPageState();
}

class _FirstLaunchSetupPageState extends State<FirstLaunchSetupPage> {
  final Set<String> _selected = <String>{};
  String _query = '';
  bool _busy = false;
  bool _offlineError = false;
  String? _error;
  CatalogDownloadProgress? _dlProgress;
  String? _phaseMessage;
  double? _phaseFraction;

  @override
  void initState() {
    super.initState();
    _checkInitialConnectivity();
  }

  Future<void> _checkInitialConnectivity() async {
    final controller = context.read<AppController>();
    final status = await controller.checkNetworkStatus();
    if (!mounted) return;
    if (!status.isOnline) {
      setState(() => _offlineError = true);
    }
  }

  Future<void> _startDownload() async {
    final controller = context.read<AppController>();
    if (_selected.isEmpty || _busy) return;

    if (controller.strictOffline) {
      setState(() {
        _error = 'Strict Offline Mode is enabled. Turn it off to download states, or continue with nationwide channels only.';
      });
      return;
    }

    final status = await controller.checkNetworkStatus();
    if (!mounted) return;
    if (!status.isOnline) {
      setState(() {
        _offlineError = true;
        _error = null;
      });
      return;
    }

    setState(() {
      _busy = true;
      _offlineError = false;
      _error = null;
      _dlProgress = null;
      _phaseMessage = 'Checking download size…';
      _phaseFraction = null;
    });

    final codes = _selected.toList()..sort();
    CatalogManifest? manifest;
    int downloadBytes = controller.services.index.estimatedDownloadBytes(codes);

    try {
      manifest = await controller.services.downloader.fetchManifest();
      downloadBytes = await controller.services.downloader.resolveDownloadSize(
        manifest,
        codes,
        fallbackIndex: controller.services.index,
      );
    } on OfflineBlockedException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Strict Offline Mode blocked the download. Turn it off to download states.';
      });
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _offlineError = _looksOffline(e);
        _error = _offlineError ? null : 'Could not reach catalog server: $e';
      });
      return;
    }

    if (!mounted) return;
    if (CatalogDownloadPolicy.needsMeteredWarning(
      downloadBytes: downloadBytes,
      status: status,
    )) {
      setState(() => _busy = false);
      final choice = await showMeteredDownloadDialog(
        context,
        downloadBytes: downloadBytes,
        status: status,
        itemLabel: codes.length == controller.services.states.length
            ? 'All US (${codes.length} states)'
            : '${codes.length} ${codes.length == 1 ? 'state' : 'states'}',
      );
      if (!mounted) return;
      if (choice == MeteredDownloadChoice.cancel || choice == null) return;
      if (choice == MeteredDownloadChoice.deferToWifi) {
        await controller.deferStatesToWifi(codes);
        await controller.completeFirstLaunchSetup(const []);
        return;
      }
      setState(() {
        _busy = true;
        _phaseMessage = 'Starting download…';
      });
    }

    try {
      await controller.completeFirstLaunchSetup(
        codes,
        manifest: manifest,
        onDownloadProgress: (p) {
          if (!mounted) return;
          setState(() {
            _dlProgress = p;
            _phaseMessage = p.message;
            _phaseFraction = p.overallFraction * 0.7;
          });
        },
        onSeedProgress: (p) {
          if (!mounted) return;
          setState(() {
            _phaseMessage = p.message;
            _phaseFraction = 0.7 + p.fraction * 0.3;
          });
        },
      );
    } on OfflineBlockedException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Strict Offline Mode blocked the download.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _offlineError = _looksOffline(e);
        _error = _offlineError ? null : '$e';
      });
    }
  }

  static bool _looksOffline(Object e) {
    final s = e.toString().toLowerCase();
    return s.contains('socketexception') ||
        s.contains('failed host lookup') ||
        s.contains('network is unreachable') ||
        s.contains('connection refused');
  }

  Future<void> _continueNationwideOnly() async {
    final controller = context.read<AppController>();
    setState(() {
      _busy = true;
      _error = null;
      _phaseMessage = 'Finishing nationwide setup…';
      _phaseFraction = null;
    });
    await controller.completeFirstLaunchSetup(const []);
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final allStates = controller.services.states;
    final allSelected =
        allStates.isNotEmpty && _selected.length == allStates.length;
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? allStates
        : allStates
              .where(
                (s) =>
                    s.name.toLowerCase().contains(q) ||
                    s.code.toLowerCase().contains(q),
              )
              .toList();

    final estDownloadBytes = controller.services.index.estimatedDownloadBytes(
      _selected,
    );
    final estStorageBytes = controller.services.index.estimatedStorageBytes(
      _selected,
    );

    if (_offlineError && !_busy) {
      return _offlineScaffold(controller);
    }

    if (_busy) {
      return _progressScaffold();
    }

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: CustomScrollView(
                key: const ValueKey('setup-state-list'),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.radar_rounded,
                                size: 32,
                                color: AppTheme.teal,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Choose your offline states',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Nationwide channels are built in. Pick states to download for offline use — you can add or remove states anytime in Offline Packs.',
                            style: TextStyle(
                              color: AppTheme.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                          if (controller.strictOffline) ...[
                            const SizedBox(height: 10),
                            Container(
                              key: const ValueKey(
                                'setup-strict-offline-banner',
                              ),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppTheme.amber.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: AppTheme.amber.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Strict Offline Mode is on',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Turn off Strict Offline Mode to download state catalogs, or continue with nationwide channels only.',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      FilledButton.tonal(
                                        key: const ValueKey(
                                          'setup-disable-strict-offline',
                                        ),
                                        onPressed: () =>
                                            controller.setStrictOffline(false),
                                        child: const Text(
                                          'Turn off Strict Offline',
                                        ),
                                      ),
                                      TextButton(
                                        key: const ValueKey(
                                          'setup-nationwide-only',
                                        ),
                                        onPressed: _continueNationwideOnly,
                                        child: const Text('Nationwide only'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 8),
                            Container(
                              key: const ValueKey('setup-error-banner'),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppTheme.danger.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: AppTheme.danger.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: AppTheme.danger,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('setup-state-search'),
                                  decoration: InputDecoration(
                                    prefixIcon: Icon(
                                      Icons.search_rounded,
                                      color: AppTheme.cyan,
                                    ),
                                    hintText: 'Search states',
                                    isDense: true,
                                  ),
                                  onChanged: (v) => setState(() => _query = v),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilterChip(
                                key: const ValueKey('setup-all-us'),
                                label: const Text('All US'),
                                selected: allSelected,
                                onSelected: (v) {
                                  setState(() {
                                    if (v) {
                                      _selected
                                        ..clear()
                                        ..addAll(allStates.map((s) => s.code));
                                    } else {
                                      _selected.clear();
                                    }
                                  });
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Automatic catalog updates',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SegmentedButton<CatalogAutoUpdateMode>(
                            key: const ValueKey('setup-auto-update-mode'),
                            showSelectedIcon: false,
                            segments: [
                              for (final mode in CatalogAutoUpdateMode.values)
                                ButtonSegment(
                                  value: mode,
                                  label: Text(
                                    mode == CatalogAutoUpdateMode.wifiAndMobile
                                        ? 'Wi-Fi + mobile'
                                        : mode.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textScaler: MediaQuery.textScalerOf(context)
                                        .clamp(maxScaleFactor: 1.15),
                                  ),
                                ),
                            ],
                            selected: {controller.autoUpdateMode},
                            onSelectionChanged: (v) =>
                                controller.setAutoUpdateMode(v.first),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate((context, i) {
                        final st = filtered[i];
                        final checked = _selected.contains(st.code);
                        final approxDisk = st.recordCount * 120;
                        return CheckboxListTile(
                          key: ValueKey('setup-state-${st.code}'),
                          dense: true,
                          value: checked,
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selected.add(st.code);
                              } else {
                                _selected.remove(st.code);
                              }
                            });
                          },
                          title: Text(
                            '${st.name} (${st.code})',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${formatCount(st.recordCount)} channels · '
                            '${formatBytes(st.downloadBytes)} download · '
                            '~${formatBytes(approxDisk)} on device',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        );
                      }, childCount: filtered.length),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                border: Border(top: BorderSide(color: AppTheme.hairline)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _selected.isEmpty
                              ? 'Select at least one state'
                              : '${_selected.length} ${_selected.length == 1 ? 'state' : 'states'} · '
                                    '${formatBytes(estDownloadBytes)} download · '
                                    '~${formatBytes(estStorageBytes)} storage',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    key: const ValueKey('setup-continue'),
                    onPressed: _selected.isEmpty ? null : _startDownload,
                    child: Text(
                      _selected.isEmpty
                          ? 'Continue'
                          : 'Continue · ${formatBytes(estDownloadBytes)}',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _offlineScaffold(AppController controller) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: GlowCard(
                key: const ValueKey('setup-offline-card'),
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.wifi_off_rounded,
                      size: 48,
                      color: AppTheme.amber,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Needs internet for first setup',
                      style: Theme.of(context).textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Connect to Wi-Fi or mobile data to download your selected states for offline use.',
                      style: TextStyle(color: AppTheme.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const ValueKey('setup-offline-retry'),
                        onPressed: () async {
                          final status = await controller.checkNetworkStatus();
                          if (!mounted) return;
                          if (status.isOnline) {
                            setState(() => _offlineError = false);
                            if (_selected.isNotEmpty) {
                              await _startDownload();
                            }
                          }
                        },
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      key: const ValueKey('setup-offline-nationwide'),
                      onPressed: _continueNationwideOnly,
                      child: const Text(
                        'Continue with nationwide channels only',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _progressScaffold() {
    final p = _dlProgress;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: GlowCard(
                key: const ValueKey('setup-progress-card'),
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.radar_rounded,
                          size: 32,
                          color: AppTheme.teal,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Downloading offline catalog',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    GradientProgressBar(value: _phaseFraction, height: 8),
                    const SizedBox(height: 12),
                    Text(
                      _phaseMessage ?? 'Preparing…',
                      style: TextStyle(color: AppTheme.textPrimary),
                    ),
                    if (p != null && p.totalBytes > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${formatBytes(p.receivedBytes)} of ${formatBytes(p.totalBytes)}',
                        style: AppTheme.mono(
                          size: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
