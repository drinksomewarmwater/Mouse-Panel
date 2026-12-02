import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'punycode.dart';

/// DNS-over-HTTPS fallback for panel requests.
///
/// Why this exists: on some phones the SYSTEM DNS cannot resolve the
/// panel's domain (e.g. a free domain such as de5.net blocked by the
/// home router's AdGuard Home filters, or by the carrier DNS on mobile
/// data), while the browser on the same phone opens the panel fine —
/// Chrome resolves through DNS-over-HTTPS. Dart's `InternetAddress
/// .lookup` (used by the normal `http` client) only uses the system
/// resolver, so the app dies with "Failed host lookup" even though the
/// network is fine and the punycode form of the domain is correct.
///
/// This client keeps the normal path first (system DNS, no behaviour
/// change for working setups) and only falls back when a request fails
/// with a DNS lookup error. The fallback resolves the hostname through
/// DNS-over-HTTPS, then opens a raw socket to the resolved IP and
/// performs the HTTPS handshake with the ORIGINAL hostname as SNI, so
/// TLS certificate verification and the Host header are exactly the
/// same as through the normal client. The panel server cannot tell
/// the difference.
///
/// CRITICAL: the fallback must NEVER resolve a DoH server's hostname
/// through the system DNS. On the affected phones the system DNS
/// resolves NOTHING (not even dns.alidns.com), so a DoH query made
/// through the normal client dies before it starts (chicken-and-egg:
/// you need DNS to ask the DoH server). The browser does not have
/// this problem because Chrome resolves the DoH server through its
/// own DoH. Therefore the PRIMARY DoH path connects DIRECTLY to the
/// resolver's IP with a raw socket + TLS (SNI = the resolver's
/// hostname); the JSON APIs through the normal client are only a
/// last resort for networks where raw sockets are blocked but the
/// system DNS still resolves the DoH hostnames.
///
/// Fallback chain for one hostname (China-friendly first: Google and
/// Cloudflare DoH are blocked or unreliable on many Chinese networks,
/// so they are last resorts only):
///   1. Raw DoH to 223.5.5.5 / 223.6.6.6 (AliDNS), SNI dns.alidns.com
///   2. Raw DoH to 119.29.29.29 (Tencent DNSPod), SNI doh.pub
///   3. Raw DoH to 8.8.8.8 (Google), SNI dns.google
///   4. Raw DoH to 1.1.1.1 (Cloudflare), SNI cloudflare-dns.com
///   5. JSON DoH APIs through the normal client (AliDNS, doh.pub,
///      Google, Cloudflare) — only reached when raw sockets fail.
/// A records are preferred; AAAA is used only when no A record exists.
/// Resolved addresses are cached for 5 minutes per hostname.
/// When every step fails, the thrown error lists each step's failure
/// reason so the cause is diagnosable instead of a bare "could not
/// resolve".
///
/// Only DNS lookup failures trigger the fallback. Any other error
/// (connection refused, TLS failure, HTTP 4xx/5xx, wrong password)
/// is rethrown unchanged.
class DohFallbackClient extends http.BaseClient {
  final http.Client _inner;

  /// Resolved IPs per hostname, with expiry.
  final Map<String, _CachedAddrs> _cache = {};

  DohFallbackClient([http.Client? inner]) : _inner = inner ?? http.Client();

  @override
  void close() => _inner.close();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Buffer the body once: the inner client consumes it, and the
    // fallback needs it again if the first attempt dies on DNS.
    final body = await request.finalize().toBytes();
    final headers = Map<String, String>.from(request.headers);
    try {
      final retry = http.Request(request.method, request.url)
        ..headers.addAll(headers)
        ..bodyBytes = body;
      return await _inner.send(retry);
    } on http.ClientException catch (e) {
      if (!_isDnsFailure(e)) rethrow;
      return _sendViaDoh(request.method, request.url, headers, body);
    } on SocketException catch (e) {
      if (!_isDnsFailure(e)) rethrow;
      return _sendViaDoh(request.method, request.url, headers, body);
    }
  }

  /// True when [error] is a DNS lookup failure (host not resolvable),
  /// as opposed to a connection/TLS/HTTP failure.
  static bool _isDnsFailure(Object error) {
    final s = error.toString();
    if (s.contains('Failed host lookup')) return true;
    if (error is SocketException) {
      final code = error.osError?.errorCode;
      // getaddrinfo EAI_NONAME ("Name or service not known").
      if (code == 7 || code == -2 || code == -3) return true;
    }
    return false;
  }

  /// Re-issue the request through the DoH fallback path, following
  /// redirects (up to 3) the same way the normal client would.
  Future<http.StreamedResponse> _sendViaDoh(
    String method,
    Uri url,
    Map<String, String> headers,
    List<int> body,
  ) async {
    var current = url;
    for (var hop = 0; hop <= 3; hop++) {
      final res = await _fetchOnce(method, current, headers, body);
      if (res.statusCode >= 300 &&
          res.statusCode < 400 &&
          res.headers.containsKey('location')) {
        final next = Uri.parse(res.headers['location']!);
        current = next.isAbsolute ? next : current.resolveUri(next);
        continue;
      }
      return http.StreamedResponse(
        Stream.value(res.bodyBytes),
        res.statusCode,
        headers: res.headers,
        contentLength: res.bodyBytes.length,
      );
    }
    throw http.ClientException(
      'Too many redirects while resolving ${url.host} via DoH fallback',
      url,
    );
  }

  /// One request through the fallback: resolve the host via DoH, then
  /// fetch over a raw socket to the resolved IP.
  Future<http.Response> _fetchOnce(
    String method,
    Uri url,
    Map<String, String> headers,
    List<int> body,
  ) async {
    var host = url.host;
    if (host.isEmpty) {
      throw http.ClientException('No hostname in URL $url', url);
    }
    // Defensive: if a percent-encoded IDN host ever reaches us (Dart's
    // Uri.parse percent-encodes non-ASCII hosts instead of converting
    // them to punycode), decode it first so the punycode conversion
    // below sees the real characters. In the app this is already done
    // by normalizePanelUrl before the URL reaches the client.
    if (host.contains('%')) {
      try {
        host = Uri.decodeComponent(host);
      } catch (_) {
        // Leave as-is; the DoH query will fail and surface the error.
      }
    }
    final asciiHost = toAsciiHost(host);
    // An IP literal needs no resolution at all (LAN installs).
    final ipLiteral = InternetAddress.tryParse(asciiHost);
    final addrs = ipLiteral != null
        ? [ipLiteral]
        : await _resolveHost(asciiHost);
    if (addrs.isEmpty) {
      // _resolveHost throws a detailed error on total failure, so
      // this is only a defensive fallback and should be unreachable.
      throw http.ClientException(
        'DoH fallback could not resolve $asciiHost',
        url,
      );
    }
    final isHttps = url.scheme == 'https';
    final port = url.hasPort ? url.port : (isHttps ? 443 : 80);
    final path = url.path.isEmpty ? '/' : url.path;
    final fullPath = url.hasQuery ? '$path?${url.query}' : path;
    Object? lastError;
    for (final ip in addrs) {
      try {
        final raw = await _fetchViaSocket(
          host: asciiHost,
          ip: ip,
          port: port,
          https: isHttps,
          method: method,
          path: fullPath,
          headers: headers,
          body: body.isEmpty ? null : body,
        );
        return http.Response.bytes(
          raw.body,
          raw.statusCode,
          headers: raw.headers,
        );
      } catch (e) {
        lastError = e;
        // Try the next resolved address.
      }
    }
    throw lastError ??
        http.ClientException('DoH fallback failed for $asciiHost', url);
  }

  // ---- DoH resolution ----

  static const _dohTimeout = Duration(seconds: 10);
  static const _cacheTtl = Duration(minutes: 5);

  /// Resolve [host] (already ASCII/punycode) to IP addresses via
  /// DNS-over-HTTPS, using the cache when fresh. Throws a
  /// [http.ClientException] listing every failed step when nothing
  /// resolves, so the cause is diagnosable.
  Future<List<InternetAddress>> _resolveHost(String host) async {
    final cached = _cache[host];
    if (cached != null && DateTime.now().isBefore(cached.expires)) {
      return cached.addrs;
    }
    final outcome = await _resolveHostUncached(host);
    if (outcome.addrs.isNotEmpty) {
      _cache[host] = _CachedAddrs(
        outcome.addrs,
        DateTime.now().add(_cacheTtl),
      );
      return outcome.addrs;
    }
    throw http.ClientException(
      'DoH fallback could not resolve $host: '
      '${outcome.failures.join('; ')}',
    );
  }

  /// Try the whole DoH chain, recording why each step failed.
  /// Raw direct-IP DoH comes FIRST: it never touches the system
  /// DNS, so it works even when the system resolver returns
  /// nothing at all (the chicken-and-egg case). The JSON APIs
  /// through the normal client are only a last resort, for
  /// networks where raw sockets are blocked but the system DNS
  /// still resolves the DoH hostnames.
  Future<_ResolveOutcome> _resolveHostUncached(String host) async {
    final failures = <String>[];
    // 1-4. DoH over a raw TLS socket to a resolver IP, with the
    // resolver hostname as SNI — needs no DNS at all.
    for (final raw in _dohRawEndpoints) {
      try {
        final addrs = await _queryDohRaw(raw, host);
        if (addrs.isNotEmpty) {
          return _ResolveOutcome(addrs, failures);
        }
        failures.add('${raw.ip}: no answer');
      } catch (e) {
        failures.add('${raw.ip} (${raw.sniHost}): ${_shortError(e)}');
      }
    }
    // 5. JSON DoH APIs over the normal client. These need the
    // system DNS to resolve the DoH hostname, so they only help
    // when the panel domain (not the DoH hostnames) is blocked.
    for (final endpoint in _dohEndpoints) {
      try {
        final addrs = await _queryDohJson(endpoint, host);
        if (addrs.isNotEmpty) {
          return _ResolveOutcome(addrs, failures);
        }
        failures.add('${endpoint.host}: no answer');
      } catch (e) {
        failures.add('${endpoint.host}: ${_shortError(e)}');
      }
    }
    return _ResolveOutcome(const [], failures);
  }

  /// JSON DoH APIs over the normal client (last resort only: they
  /// need the system DNS to resolve the DoH hostname). AliDNS and
  /// doh.pub are Chinese resolvers reachable from Chinese networks;
  /// Google and Cloudflare DoH are blocked or unreliable there, so
  /// they are last resorts only.
  static const _dohEndpoints = <_DohEndpoint>[
    _DohEndpoint('dns.alidns.com', '/resolve'),
    _DohEndpoint('doh.pub', '/dns-query'),
    _DohEndpoint('dns.google', '/resolve'),
    _DohEndpoint('cloudflare-dns.com', '/dns-query'),
  ];

  /// DoH over a raw TLS socket to a resolver IP, with the resolver
  /// hostname as SNI — needs no DNS at all. AliDNS IPs first (they
  /// are reachable from Chinese networks), Tencent DNSPod next,
  /// 8.8.8.8 / 1.1.1.1 last.
  static const _dohRawEndpoints = <_DohRawEndpoint>[
    _DohRawEndpoint('223.5.5.5', 'dns.alidns.com', '/resolve'),
    _DohRawEndpoint('223.6.6.6', 'dns.alidns.com', '/resolve'),
    _DohRawEndpoint('119.29.29.29', 'doh.pub', '/dns-query'),
    _DohRawEndpoint('8.8.8.8', 'dns.google', '/resolve'),
    _DohRawEndpoint('1.1.1.1', 'cloudflare-dns.com', '/dns-query'),
  ];

  /// One DoH JSON query (A first, then AAAA) through [endpoint].
  Future<List<InternetAddress>> _queryDohJson(
    _DohEndpoint endpoint,
    String host,
  ) async {
    for (final type in [1, 28]) {
      final uri = Uri.https(endpoint.host, endpoint.path, {
        'name': host,
        'type': type.toString(),
      });
      final res = await _inner
          .get(uri, headers: {'Accept': 'application/dns-json'})
          .timeout(_dohTimeout);
      if (res.statusCode != 200) continue;
      final addrs = _parseDohJson(res.body, type);
      if (addrs.isNotEmpty) return addrs;
    }
    return [];
  }

  /// One DoH JSON query over a raw TLS socket to a resolver IP.
  ///
  /// The socket timeout is the short DoH timeout (10s), not the 30s
  /// panel-request timeout: a blackholed resolver (TCP connects but
  /// TLS never answers, as the sandbox does to AliDNS) must fail fast
  /// so the chain moves on to the next endpoint instead of burning
  /// 30s per query type.
  Future<List<InternetAddress>> _queryDohRaw(
    _DohRawEndpoint endpoint,
    String host,
  ) async {
    final ip = InternetAddress(endpoint.ip);
    for (final type in [1, 28]) {
      final path =
          '${endpoint.path}?name=${Uri.encodeQueryComponent(host)}&type=$type';
      final raw = await _fetchViaSocket(
        host: endpoint.sniHost,
        ip: ip,
        port: 443,
        https: true,
        method: 'GET',
        path: path,
        headers: {'Accept': 'application/dns-json'},
        body: null,
        timeout: _dohTimeout,
      );
      if (raw.statusCode != 200) continue;
      final addrs = _parseDohJson(utf8.decode(raw.body), type);
      if (addrs.isNotEmpty) return addrs;
    }
    return [];
  }

  /// Parse a DoH JSON response body, keeping only answers of [type]
  /// (1 = A, 28 = AAAA) with Status 0.
  static List<InternetAddress> _parseDohJson(String body, int type) {
    try {
      final j = jsonDecode(body) as Map<String, dynamic>;
      if (j['Status'] != 0) return [];
      final answers = (j['Answer'] as List?) ?? [];
      final out = <InternetAddress>[];
      for (final a in answers) {
        final m = a as Map<String, dynamic>;
        if (m['type'] != type) continue;
        final data = m['data'] as String?;
        if (data == null) continue;
        final addr = InternetAddress.tryParse(data);
        if (addr != null) out.add(addr);
      }
      return out;
    } catch (_) {
      return [];
    }
  }
}

/// Outcome of one full DoH chain attempt: the resolved addresses
/// (empty when nothing resolved) plus one short failure reason per
/// endpoint tried, so a total failure can say exactly what went
/// wrong instead of a bare "could not resolve".
class _ResolveOutcome {
  final List<InternetAddress> addrs;
  final List<String> failures;

  const _ResolveOutcome(this.addrs, this.failures);
}

/// One-line reason for a DoH step failure, for the diagnosable
/// error message. Keeps the useful part (DNS failure, OS error,
/// timeout, HTTP status) and drops the verbose exception wrapper.
String _shortError(Object e) {
  if (e is TimeoutException) return 'timed out';
  if (e is SocketException) {
    final s = e.toString();
    if (s.contains('Failed host lookup')) return 'system DNS cannot resolve';
    final code = e.osError?.errorCode;
    final msg = e.osError?.message ?? e.message;
    if (code != null) return 'OS error $code: $msg';
    return msg.isEmpty ? 'socket error' : msg;
  }
  if (e is http.ClientException) {
    final m = e.message;
    // Strip the "ClientException with SocketException: ..." wrapper.
    final idx = m.lastIndexOf(': ');
    final short = idx >= 0 ? m.substring(idx + 2) : m;
    return short.length > 120 ? short.substring(0, 120) : short;
  }
  final s = e.toString();
  final firstLine = s.split('\n').first;
  return firstLine.length > 120
      ? firstLine.substring(0, 120)
      : firstLine;
}

class _CachedAddrs {
  final List<InternetAddress> addrs;
  final DateTime expires;

  const _CachedAddrs(this.addrs, this.expires);
}

class _DohEndpoint {
  final String host;
  final String path;

  const _DohEndpoint(this.host, this.path);
}

class _DohRawEndpoint {
  final String ip;
  final String sniHost;
  final String path;

  const _DohRawEndpoint(this.ip, this.sniHost, this.path);
}

/// One raw HTTP/1.1 response: status, headers, body bytes.
class _RawResponse {
  final int statusCode;
  final Map<String, String> headers;
  final List<int> body;

  const _RawResponse(this.statusCode, this.headers, this.body);
}

/// Minimal HTTP/1.1 over a raw socket.
///
/// The socket is opened to [ip] (already resolved, e.g. via DoH).
/// For HTTPS the TLS handshake uses [host] for SNI and certificate
/// verification, so the server sees the original hostname — the same
/// request the normal client would send. `Connection: close` keeps the
/// exchange to one request per socket; the panel API is low-volume,
/// so this is fine.
Future<_RawResponse> _fetchViaSocket({
  required String host,
  required InternetAddress ip,
  required int port,
  required bool https,
  required String method,
  required String path,
  required Map<String, String> headers,
  List<int>? body,
  Duration timeout = const Duration(seconds: 30),
}) async {
  Socket socket = await Socket.connect(
    ip,
    port,
    timeout: timeout,
  );
  if (https) {
    socket = await SecureSocket.secure(
      socket,
      host: host,
    ).timeout(timeout);
  }
  try {
    final out = StringBuffer('$method $path HTTP/1.1\r\n');
    var hasHost = false;
    var hasContentLength = false;
    headers.forEach((k, v) {
      final lk = k.toLowerCase();
      if (lk == 'host') hasHost = true;
      if (lk == 'content-length') hasContentLength = true;
      out.write('$k: $v\r\n');
    });
    if (!hasHost) {
      final defaultPort = https ? 443 : 80;
      out.write(
        'Host: $host${port == defaultPort ? '' : ':$port'}\r\n',
      );
    }
    if (body != null && body.isNotEmpty && !hasContentLength) {
      out.write('Content-Length: ${body.length}\r\n');
    }
    out.write('Connection: close\r\n\r\n');
    socket.add(utf8.encode(out.toString()));
    if (body != null && body.isNotEmpty) socket.add(body);
    await socket.flush();

    // Read until the response is complete (headers + full body), or
    // the server closes the connection — whichever comes first.
    final completer = Completer<_RawResponse>();
    final buf = <int>[];
    late StreamSubscription<List<int>> sub;
    void finish({bool allowPartial = false}) {
      if (completer.isCompleted) return;
      try {
        completer.complete(
          _parseRawResponse(buf, allowPartial: allowPartial),
        );
      } catch (e) {
        completer.completeError(e);
      }
    }

    sub = socket.listen(
      (chunk) {
        buf.addAll(chunk);
        if (_rawResponseComplete(buf)) {
          finish();
          sub.cancel();
        }
      },
      onError: (Object e) {
        if (!completer.isCompleted) completer.completeError(e);
      },
      onDone: () => finish(allowPartial: true),
      cancelOnError: true,
    );
    final result = await completer.future.timeout(timeout);
    await sub.cancel();
    return result;
  } finally {
    await socket.close();
  }
}

/// True when [buf] holds a complete HTTP response: headers terminated
/// and the body fully received (Content-Length satisfied, chunked
/// terminator seen, or a status that carries no body).
bool _rawResponseComplete(List<int> buf) {
  final head = _splitHead(buf);
  if (head == null) return false;
  final headers = head.headers;
  final bodyStart = head.bodyStart;
  final transferEncoding =
      (headers['transfer-encoding'] ?? '').toLowerCase();
  if (transferEncoding.contains('chunked')) {
    return _chunkedBodyComplete(buf, bodyStart);
  }
  final length = int.tryParse(headers['content-length'] ?? '');
  if (length != null) return buf.length - bodyStart >= length;
  // No length and not chunked: a 204/304/1xx response has no body.
  final status = head.statusCode;
  if (status == 204 || status == 304 || (status >= 100 && status < 200)) {
    return true;
  }
  // Otherwise the body ends when the server closes the connection.
  return false;
}

class _Head {
  final int statusCode;
  final Map<String, String> headers;
  final int bodyStart;

  const _Head(this.statusCode, this.headers, this.bodyStart);
}

/// Split [buf] into status + headers + body offset, or null when the
/// header block is not fully received yet.
_Head? _splitHead(List<int> buf) {
  // Find the \r\n\r\n terminator.
  var end = -1;
  for (var i = 0; i + 3 < buf.length; i++) {
    if (buf[i] == 13 &&
        buf[i + 1] == 10 &&
        buf[i + 2] == 13 &&
        buf[i + 3] == 10) {
      end = i;
      break;
    }
  }
  if (end < 0) return null;
  final headText = utf8.decode(buf.sublist(0, end));
  final lines = headText.split('\r\n');
  if (lines.isEmpty) return null;
  final statusParts = lines[0].split(' ');
  if (statusParts.length < 2) return null;
  final status = int.tryParse(statusParts[1]);
  if (status == null) return null;
  final headers = <String, String>{};
  for (var i = 1; i < lines.length; i++) {
    final line = lines[i];
    final colon = line.indexOf(':');
    if (colon <= 0) continue;
    final key = line.substring(0, colon).trim().toLowerCase();
    final value = line.substring(colon + 1).trim();
    // Multiple values of one header are joined like package:http does.
    headers[key] =
        headers.containsKey(key) ? '${headers[key]}, $value' : value;
  }
  return _Head(status, headers, end + 4);
}

/// True when the chunked body starting at [bodyStart] in [buf] has
/// its terminating `0\r\n\r\n` chunk.
bool _chunkedBodyComplete(List<int> buf, int bodyStart) {
  var i = bodyStart;
  while (true) {
    // Read the chunk-size line.
    var lineEnd = -1;
    for (var j = i; j + 1 < buf.length; j++) {
      if (buf[j] == 13 && buf[j + 1] == 10) {
        lineEnd = j;
        break;
      }
    }
    if (lineEnd < 0) return false;
    final sizeText = utf8
        .decode(buf.sublist(i, lineEnd))
        .split(';')[0]
        .trim();
    final size = int.tryParse(sizeText, radix: 16);
    if (size == null) return false;
    i = lineEnd + 2 + size + 2; // size line + data + trailing CRLF
    if (size == 0) return i <= buf.length;
    if (i > buf.length) return false;
  }
}

/// Parse a complete raw HTTP response from [buf]. When [allowPartial]
/// is true (server closed the connection), a body without a declared
/// length is whatever remains after the headers.
_RawResponse _parseRawResponse(
  List<int> buf, {
  bool allowPartial = false,
}) {
  final head = _splitHead(buf);
  if (head == null) {
    throw const HttpException('Incomplete HTTP response headers');
  }
  final headers = head.headers;
  final transferEncoding =
      (headers['transfer-encoding'] ?? '').toLowerCase();
  List<int> body;
  if (transferEncoding.contains('chunked')) {
    body = _decodeChunked(buf, head.bodyStart);
  } else {
    final length = int.tryParse(headers['content-length'] ?? '');
    if (length != null) {
      final available = buf.length - head.bodyStart;
      if (available < length && !allowPartial) {
        throw const HttpException('Incomplete HTTP response body');
      }
      body = buf.sublist(
        head.bodyStart,
        head.bodyStart + (available < length ? available : length),
      );
    } else {
      // Body runs to end of connection (or end of buffer).
      body = buf.sublist(head.bodyStart);
    }
  }
  return _RawResponse(head.statusCode, headers, body);
}

/// Decode a chunked transfer-encoded body starting at [start].
List<int> _decodeChunked(List<int> buf, int start) {
  final out = <int>[];
  var i = start;
  while (true) {
    var lineEnd = -1;
    for (var j = i; j + 1 < buf.length; j++) {
      if (buf[j] == 13 && buf[j + 1] == 10) {
        lineEnd = j;
        break;
      }
    }
    if (lineEnd < 0) break;
    final sizeText = utf8
        .decode(buf.sublist(i, lineEnd))
        .split(';')[0]
        .trim();
    final size = int.tryParse(sizeText, radix: 16);
    if (size == null || size == 0) break;
    final dataStart = lineEnd + 2;
    final dataEnd = dataStart + size;
    if (dataEnd > buf.length) break;
    out.addAll(buf.sublist(dataStart, dataEnd));
    i = dataEnd + 2; // skip trailing CRLF
  }
  return out;
}
