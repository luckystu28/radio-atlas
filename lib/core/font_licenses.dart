import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const fontLicenseAssets = {
  'Inter': 'assets/fonts/Inter-OFL.txt',
  'JetBrains Mono': 'assets/fonts/JetBrainsMono-OFL.txt',
};

bool _registered = false;

void registerFontLicenses() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    final gpl = await rootBundle.loadString('assets/legal/GPL-3.0.txt', cache: false);
    yield LicenseEntryWithLineBreaks(
      const ['Radio Atlas'],
      '$gplNotice\n\nSource code: https://github.com/luckystu28/radio-atlas\n\n$gpl',
    );
    for (final entry in fontLicenseAssets.entries) {
      final text = await rootBundle.loadString(entry.value, cache: false);
      yield LicenseEntryWithLineBreaks([entry.key], text);
    }
  });
}

const gplNotice =
    'Radio Atlas is free software, licensed under the GNU General Public '
    'License version 3 (GPL-3.0). You may redistribute and modify it under '
    'that license. It comes with ABSOLUTELY NO WARRANTY.';
