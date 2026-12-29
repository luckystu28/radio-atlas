import 'dart:async';
import 'dart:io';

class OfflineBlockedException implements Exception {
  OfflineBlockedException([this.message = 'Strict offline mode blocked a network request.']);
  final String message;
  @override
  String toString() => message;
}

/// Central switch for Strict Offline Mode (zero outbound network requests).
class NetworkGate {
  NetworkGate({this.strictOffline = false});

  bool strictOffline;
  int blockedAttempts = 0;
  int allowedRequests = 0;

  void ensureOnline([String? reason]) {
    if (strictOffline) {
      blockedAttempts++;
      throw OfflineBlockedException(
        reason ?? 'Strict offline mode blocked a network request.',
      );
    }
    allowedRequests++;
  }

  Future<T> guard<T>(Future<T> Function() action, {String? reason}) {
    ensureOnline(reason);
    return action();
  }
}

class StrictOfflineHttpOverrides extends HttpOverrides {
  static NetworkGate? gate;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    return _GuardedHttpClient(client);
  }
}

class _GuardedHttpClient implements HttpClient {
  _GuardedHttpClient(this._inner);
  final HttpClient _inner;

  void _check() {
    final gate = StrictOfflineHttpOverrides.gate;
    if (gate != null && gate.strictOffline) {
      gate.blockedAttempts++;
      throw OfflineBlockedException();
    }
    gate?.allowedRequests++;
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    _check();
    return _inner.openUrl(method, url);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    _check();
    return _inner.getUrl(url);
  }

  @override
  Future<HttpClientRequest> open(String method, String host, int port, String path) {
    _check();
    return _inner.open(method, host, port, path);
  }

  @override
  set userAgent(String? value) => _inner.userAgent = value;

  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;

  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
