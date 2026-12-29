import 'package:material_ui/material_ui.dart';

import '../core/formatters.dart';
import '../core/theme/app_theme.dart';
import '../data/models/frequency_record.dart';
import 'ui_kit.dart';

class FrequencyTile extends StatelessWidget {
  const FrequencyTile({
    super.key,
    required this.record,
    required this.onTap,
    this.onFavorite,
  });

  final FrequencyRecord record;
  final VoidCallback onTap;
  final VoidCallback? onFavorite;

  @override
  Widget build(BuildContext context) {
    final color = serviceColor(record.serviceType);
    final freq = formatFrequency(record.frequencyHz);
    final split = freq.lastIndexOf(' ');
    final value = split < 0 ? freq : freq.substring(0, split);
    final unit = split < 0 ? '' : freq.substring(split + 1);
    final licensee = record.licensee;
    final showLicensee = licensee != null && licensee != record.displayName;
    final radius = BorderRadius.circular(AppTheme.radiusMd);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Material(
        color: AppTheme.card,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: const Color(0x1A8FB4FF)),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF152043), Color(0xFF111A36)],
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 4,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [color, color.withValues(alpha: 0.35)],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Flexible(
                                child: Text(
                                  value,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.mono(size: 19, weight: FontWeight.w700, letterSpacing: -0.3),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                unit,
                                style: AppTheme.mono(size: 11, weight: FontWeight.w500, color: AppTheme.textSecondary),
                              ),
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: const Color(0x1A8FB4FF),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  record.mode,
                                  style: AppTheme.mono(size: 10.5, weight: FontWeight.w600, color: AppTheme.textSecondary),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            record.displayName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.25),
                          ),
                          if (showLicensee)
                            Text(
                              licensee,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                            ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              ServiceChip(label: record.serviceType, color: color),
                              if (record.placeName.isNotEmpty)
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 220),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.place_outlined, size: 13, color: AppTheme.textMuted),
                                      const SizedBox(width: 2),
                                      Flexible(
                                        child: Text(
                                          record.placeName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (record.tone != null)
                                Text(
                                  record.tone!,
                                  style: AppTheme.mono(size: 11, weight: FontWeight.w500, color: AppTheme.textSecondary),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (onFavorite != null)
                    Center(
                      child: IconButton(
                        tooltip: record.isFavorite ? 'Remove favorite' : 'Add favorite',
                        icon: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                          child: Icon(
                            record.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                            key: ValueKey(record.isFavorite),
                            color: record.isFavorite ? AppTheme.amber : AppTheme.textMuted,
                          ),
                        ),
                        onPressed: onFavorite,
                      ),
                    )
                  else
                    const SizedBox(width: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
