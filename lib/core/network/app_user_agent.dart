import 'package:package_info_plus/package_info_plus.dart';

/// Identifies outgoing app requests using the installed app's version.
class AppUserAgent {
  static String? _cached;

  static Future<String> get() async {
    final cached = _cached;
    if (cached != null) return cached;
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isEmpty) {
        return 'RadioAtlas (com.radioatlas.radio_atlas)';
      }
      final name = info.packageName.isEmpty
          ? 'com.radioatlas.radio_atlas'
          : info.packageName;
      return _cached = 'RadioAtlas/${info.version} ($name)';
    } catch (_) {
      return 'RadioAtlas (com.radioatlas.radio_atlas)';
    }
  }
}
