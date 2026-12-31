import 'package:material_ui/material_ui.dart';

import '../core/network/connectivity_probe.dart';

/// Shared automatic-update choices. The chips wrap onto additional lines when
/// the screen is narrow or the text is enlarged, so every label stays readable.
class CatalogAutoUpdateChoice extends StatelessWidget {
  const CatalogAutoUpdateChoice({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final CatalogAutoUpdateMode value;
  final ValueChanged<CatalogAutoUpdateMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final mode in CatalogAutoUpdateMode.values)
          ChoiceChip(
            label: Text(mode.label),
            selected: value == mode,
            showCheckmark: false,
            onSelected: (selected) {
              if (selected) onChanged(mode);
            },
          ),
      ],
    );
  }
}
