import 'package:material_ui/material_ui.dart';

import '../core/formatters.dart';
import '../core/network/connectivity_probe.dart';
import '../core/theme/app_theme.dart';

/// Warns the user before a large download on mobile data or a metered connection.
/// Returns [MeteredDownloadChoice.confirm], [MeteredDownloadChoice.deferToWifi],
/// or [MeteredDownloadChoice.cancel].
Future<MeteredDownloadChoice?> showMeteredDownloadDialog(
  BuildContext context, {
  required int downloadBytes,
  required NetworkStatus status,
  required String itemLabel,
}) {
  return showDialog<MeteredDownloadChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('metered-download-dialog'),
      icon: Icon(Icons.signal_cellular_alt_rounded, color: AppTheme.amber),
      title: const Text('Download on metered network?'),
      content: Text(
        'Downloading $itemLabel (${formatBytes(downloadBytes)}) over ${status.label} '
        'may use cellular data. You can download now, wait for Wi-Fi, or cancel.',
      ),
      actions: [
        TextButton(
          key: const ValueKey('metered-cancel'),
          onPressed: () => Navigator.pop(ctx, MeteredDownloadChoice.cancel),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          key: const ValueKey('metered-defer'),
          onPressed: () =>
              Navigator.pop(ctx, MeteredDownloadChoice.deferToWifi),
          child: const Text('Defer to Wi-Fi'),
        ),
        FilledButton(
          key: const ValueKey('metered-confirm'),
          onPressed: () => Navigator.pop(ctx, MeteredDownloadChoice.confirm),
          child: const Text('Download now'),
        ),
      ],
    ),
  );
}
