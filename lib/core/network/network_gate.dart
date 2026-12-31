import 'dart:async';
import 'dart:io';

class OfflineBlockedException implements Exception {
  OfflineBlockedException([
    this.message = 'Strict offline mode blocked a network request.',
  ]);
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
  Duration get idleTimeout => _inner.idleTimeout;

  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;

  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;

  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;

  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;

  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;

  @override
  bool get autoUncompress => _inner.autoUncompress;

  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;

  @override
  String? get userAgent => _inner.userAgent;

  @override
  set userAgent(String? value) => _inner.userAgent = value;

  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) {
    _check();
    return _inner.open(method, host, port, path);
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    _check();
    return _inner.openUrl(method, url);
  }

  @override
  Future<HttpClientRequest> get(String host, int port, String path) {
    _check();
    return _inner.get(host, port, path);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    _check();
    return _inner.getUrl(url);
  }

  @override
  Future<HttpClientRequest> post(String host, int port, String path) {
    _check();
    return _inner.post(host, port, path);
  }

  @override
  Future<HttpClientRequest> postUrl(Uri url) {
    _check();
    return _inner.postUrl(url);
  }

  @override
  Future<HttpClientRequest> put(String host, int port, String path) {
    _check();
    return _inner.put(host, port, path);
  }

  @override
  Future<HttpClientRequest> putUrl(Uri url) {
    _check();
    return _inner.putUrl(url);
  }

  @override
  Future<HttpClientRequest> delete(String host, int port, String path) {
    _check();
    return _inner.delete(host, port, path);
  }

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) {
    _check();
    return _inner.deleteUrl(url);
  }

  @override
  Future<HttpClientRequest> patch(String host, int port, String path) {
    _check();
    return _inner.patch(host, port, path);
  }

  @override
  Future<HttpClientRequest> patchUrl(Uri url) {
    _check();
    return _inner.patchUrl(url);
  }

  @override
  Future<HttpClientRequest> head(String host, int port, String path) {
    _check();
    return _inner.head(host, port, path);
  }

  @override
  Future<HttpClientRequest> headUrl(Uri url) {
    _check();
    return _inner.headUrl(url);
  }

  @override
  set authenticate(
    Future<bool> Function(Uri url, String scheme, String? realm)? value,
  ) => _inner.authenticate = value;

  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(
      Uri url,
      String? proxyHost,
      int? proxyPort,
    )?
    value,
  ) => _inner.connectionFactory = value;

  @override
  set findProxy(String Function(Uri url)? value) => _inner.findProxy = value;

  @override
  set authenticateProxy(
    Future<bool> Function(String host, int port, String scheme, String? realm)?
    value,
  ) => _inner.authenticateProxy = value;

  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? value,
  ) => _inner.badCertificateCallback = value;

  @override
  set keyLog(Function(String line)? value) => _inner.keyLog = value;

  @override
  void addCredentials(
    Uri url,
    String realm,
    HttpClientCredentials credentials,
  ) => _inner.addCredentials(url, realm, credentials);

  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) => _inner.addProxyCredentials(host, port, realm, credentials);

  @override
  void close({bool force = false}) => _inner.close(force: force);
}
