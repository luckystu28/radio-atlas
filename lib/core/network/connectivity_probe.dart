import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// High-level transport type for the device's active network.
enum NetworkConnectionType { wifi, mobile, ethernet, other, none }

/// Snapshot of the device's current network connectivity and metered state.
class NetworkStatus {
  const NetworkStatus({required this.type, required this.isMetered});

  static const wifiUnmetered = NetworkStatus(
    type: NetworkConnectionType.wifi,
    isMetered: false,
  );
  static const wifiMetered = NetworkStatus(
    type: NetworkConnectionType.wifi,
    isMetered: true,
  );
  static const mobile = NetworkStatus(
    type: NetworkConnectionType.mobile,
    isMetered: true,
  );
  static const offline = NetworkStatus(
    type: NetworkConnectionType.none,
    isMetered: false,
  );

  final NetworkConnectionType type;
  final bool isMetered;

  bool get isOnline => type != NetworkConnectionType.none;

  /// True when on cellular data or an OS-flagged metered connection (e.g. hotspot).
  bool get isMobileOrMetered =>
      isMetered || type == NetworkConnectionType.mobile;

  String get label {
    if (!isOnline) return 'Offline';
    if (type == NetworkConnectionType.mobile) return 'mobile data';
    if (isMetered) return 'a metered connection';
    if (type == NetworkConnectionType.wifi) return 'Wi-Fi';
    return 'network';
  }
}

/// Small fakeable abstraction for checking network type and metered status.
abstract class ConnectivityProbe {
  Future<NetworkStatus> check();
}

/// Android platform-channel probe backed by ConnectivityManager
/// (uses ACCESS_NETWORK_STATE permission).
class PlatformConnectivityProbe implements ConnectivityProbe {
  const PlatformConnectivityProbe({
    this.channel = const MethodChannel(
      'com.radioatlas.radio_atlas/connectivity',
    ),
  });

  final MethodChannel channel;

  @override
  Future<NetworkStatus> check() async {
    try {
      final raw = await channel.invokeMapMethod<String, dynamic>(
        'getNetworkStatus',
      );
      if (raw == null) return _unknownMetered;
      final rawType = raw['type'];
      final typeStr = rawType is String ? rawType.toLowerCase() : 'other';
      final type = switch (typeStr) {
        'wifi' => NetworkConnectionType.wifi,
        'mobile' => NetworkConnectionType.mobile,
        'ethernet' => NetworkConnectionType.ethernet,
        'none' => NetworkConnectionType.none,
        _ => NetworkConnectionType.other,
      };
      final rawMetered = raw['metered'];
      if (type == NetworkConnectionType.other || rawMetered is! bool) {
        return NetworkStatus(type: type, isMetered: true);
      }
      return NetworkStatus(type: type, isMetered: rawMetered);
    } on MissingPluginException {
      // Non-Android / desktop test harness fallback.
      if (!kIsWeb && Platform.isAndroid) {
        return _unknownMetered;
      }
      return NetworkStatus.wifiUnmetered;
    } catch (_) {
      return _unknownMetered;
    }
  }

  static const _unknownMetered = NetworkStatus(
    type: NetworkConnectionType.other,
    isMetered: true,
  );
}

/// Controllable probe for unit and widget tests.
class FakeConnectivityProbe implements ConnectivityProbe {
  FakeConnectivityProbe([this.status = NetworkStatus.wifiUnmetered]);

  NetworkStatus status;
  int checks = 0;

  @override
  Future<NetworkStatus> check() async {
    checks++;
    return status;
  }
}

/// User preference for automatic background catalog updates.
enum CatalogAutoUpdateMode {
  off('off', 'Off'),
  wifiOnly('wifi_only', 'Wi-Fi only'),
  wifiAndMobile('wifi_and_mobile', 'Wi-Fi + mobile data');

  const CatalogAutoUpdateMode(this.storageValue, this.label);

  final String storageValue;
  final String label;

  static CatalogAutoUpdateMode fromStorage(String? value) {
    for (final mode in values) {
      if (mode.storageValue == value) return mode;
    }
    return CatalogAutoUpdateMode.wifiOnly;
  }
}

/// User decision when warned before a large download on mobile/metered data.
enum MeteredDownloadChoice { confirm, deferToWifi, cancel }

/// Central download/update gating rules shared by setup, Offline tab, and Settings.
class CatalogDownloadPolicy {
  /// Downloads at or above 2 MB trigger a data-usage confirmation dialog when
  /// the device is on mobile data or an OS-flagged metered connection.
  ///
  /// Single states are typically 20 KB–850 KB; multi-state batches (~4+ states),
  /// "All US" (~9.5 MB), or legacy full-pack downloads (~9.6 MB) cross 2 MB.
  static const int meteredWarningThresholdBytes = 2 * 1024 * 1024;

  static bool needsMeteredWarning({
    required int downloadBytes,
    required NetworkStatus status,
  }) =>
      status.isOnline &&
      status.isMobileOrMetered &&
      downloadBytes >= meteredWarningThresholdBytes;

  static bool allowsBackgroundDownload({
    required CatalogAutoUpdateMode mode,
    required NetworkStatus status,
    required bool strictOffline,
  }) {
    if (strictOffline) return false;
    if (!status.isOnline) return false;
    return switch (mode) {
      CatalogAutoUpdateMode.off => false,
      CatalogAutoUpdateMode.wifiOnly => !status.isMobileOrMetered,
      CatalogAutoUpdateMode.wifiAndMobile => true,
    };
  }
}
