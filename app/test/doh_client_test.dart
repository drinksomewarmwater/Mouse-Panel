import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mouse_panel/api/doh_client.dart';

/// Inner client that always fails with the exact DNS error the user's
/// phone produces, so the DoH fallback path is exercised.
class _DnsFailingClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw http.ClientException(
      "ClientException with SocketException: Failed host lookup: "
      "'${request.url.host}' (OS Error: No address associated with "
      "hostname, errno = 7)",
      request.url,
    );
  }
}

/// Inner client that answers from a canned map (normal path).
class _CannedClient extends http.BaseClient {
  final Map<String, http.Response> responses;
  int calls = 0;

  _CannedClient(this.responses);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    final res = responses[request.url.toString()] ??
        http.Response('{"error": "not found"}', 404);
    return http.StreamedResponse(
      Stream.value(res.bodyBytes),
      res.statusCode,
      headers: res.headers,
    );
  }
}

// The real panel host (punycode) and its Chinese form.
const _panelHost = 'tz.xn--t1rz4fgxwfoe.de5.net';
const _panelHostCn = 'tz.多喝热水.de5.net';
const _panelPort = 8443;

/// Inner client simulating the user's phone on a Chinese network: the
/// panel host and Google/Cloudflare DoH are unresolvable (system DNS
/// blocks the free domain; dns.google and cloudflare-dns.com are
/// blocked/unreliable), but AliDNS and doh.pub resolve fine (real
/// HTTP). The fallback must then succeed through AliDNS.
class _ChinaBlockingClient extends http.BaseClient {
  final http.Client _real = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final host = request.url.host;
    // The panel host (punycode), the Chinese form (which Uri.parse
    // percent-encodes, hence the '%' check), and Google/Cloudflare
    // DoH are all unresolvable from the phone.
    final blocked = host == _panelHost ||
        host.contains('%') ||
        host == 'dns.google' ||
        host == 'cloudflare-dns.com';
    if (blocked) {
      throw http.ClientException(
        "ClientException with SocketException: Failed host lookup: "
        "'$host' (OS Error: No address associated with hostname, "
        "errno = 7)",
        request.url,
      );
    }
    return _real.send(request);
  }
}

/// Inner client simulating a phone whose system DNS resolves
/// NOTHING at all — not the panel host, not even the DoH server
/// hostnames (dns.alidns.com, doh.pub, dns.google,
/// cloudflare-dns.com). This is the chicken-and-egg case: a DoH
/// query made through the normal client dies before it starts,
/// because it needs DNS to reach the DoH server. The only way to
/// resolve is the raw direct-IP DoH path (raw socket to the
/// resolver IP, SNI = resolver hostname, no DNS involved).
class _TotalDnsFailureClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw http.ClientException(
      "ClientException with SocketException: Failed host lookup: "
      "'${request.url.host}' (OS Error: No address associated with "
      "hostname, errno = 7)",
      request.url,
    );
  }
}

void main() {
  group('DohFallbackClient', () {
    test('normal path still works (no fallback when DNS is fine)',
        () async {
      final inner = _CannedClient({
        'https://$_panelHost:$_panelPort/api/setup-state':
            http.Response('{"needs_setup": false}', 200,
                headers: {'content-type': 'application/json'}),
      });
      final client = DohFallbackClient(inner);
      final res = await client.get(
        Uri.parse('https://$_panelHost:$_panelPort/api/setup-state'),
      );
      expect(res.statusCode, 200);
      expect(jsonDecode(res.body)['needs_setup'], false);
      expect(inner.calls, 1);
    });

    test(
        'fallback resolves the punycode host via DoH and fetches the '
        'real panel (system DNS simulated as broken)', () async {
      final client = DohFallbackClient(_DnsFailingClient());
      final res = await client
          .get(Uri.parse('https://$_panelHost:$_panelPort/api/setup-state'))
          .timeout(const Duration(seconds: 60));
      expect(res.statusCode, 200);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      expect(body.containsKey('needs_setup'), isTrue);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test(
        'fallback works for the Chinese domain too (normalized to '
        'punycode before the DoH query)', () async {
      final client = DohFallbackClient(_DnsFailingClient());
      final res = await client
          .get(Uri.parse('https://$_panelHostCn:$_panelPort/api/setup-state'))
          .timeout(const Duration(seconds: 60));
      expect(res.statusCode, 200);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      expect(body.containsKey('needs_setup'), isTrue);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('fallback POST sends the body and reads the JSON error reply',
        () async {
      // Wrong password on purpose: the panel must answer 401 with a
      // JSON error body through the fallback path.
      final client = DohFallbackClient(_DnsFailingClient());
      final res = await client
          .post(
            Uri.parse('https://$_panelHost:$_panelPort/api/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': 'admin',
              'password': 'definitely-wrong-password',
            }),
          )
          .timeout(const Duration(seconds: 60));
      expect(res.statusCode, 401);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      expect(body['error'], isNotEmpty);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test(
        'fallback uses AliDNS when Google/Cloudflare DoH are blocked '
        '(Chinese network)', () async {
      // The user's phone: system DNS fails for the panel host, and
      // dns.google / cloudflare-dns.com are unreachable, so the old
      // fallback died with "DoH fallback could not resolve". AliDNS
      // must now resolve the host and fetch the real panel.
      final client = DohFallbackClient(_ChinaBlockingClient());
      final res = await client
          .get(Uri.parse('https://$_panelHost:$_panelPort/api/setup-state'))
          .timeout(const Duration(seconds: 60));
      expect(res.statusCode, 200);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      expect(body.containsKey('needs_setup'), isTrue);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test(
        'AliDNS fallback works for the Chinese domain too when '
        'Google/Cloudflare DoH are blocked', () async {
      final client = DohFallbackClient(_ChinaBlockingClient());
      final res = await client
          .get(Uri.parse('https://$_panelHostCn:$_panelPort/api/setup-state'))
          .timeout(const Duration(seconds: 60));
      expect(res.statusCode, 200);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      expect(body.containsKey('needs_setup'), isTrue);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test(
        'fallback resolves via direct-IP DoH when system DNS '
        'resolves NOTHING (chicken-and-egg)', () async {
      // The user's phone, worst case: the system DNS cannot
      // resolve the panel host AND cannot resolve dns.alidns.com
      // either, so every DoH JSON query through the normal client
      // fails before it starts. The raw direct-IP path (socket to
      // 223.5.5.5, SNI dns.alidns.com) must still resolve the
      // panel host and fetch the real panel.
      final client = DohFallbackClient(_TotalDnsFailureClient());
      final res = await client
          .get(Uri.parse('https://$_panelHost:$_panelPort/api/setup-state'))
          .timeout(const Duration(seconds: 90));
      expect(res.statusCode, 200);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      expect(body.containsKey('needs_setup'), isTrue);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test(
        'chicken-and-egg case works for the Chinese domain too',
        () async {
      final client = DohFallbackClient(_TotalDnsFailureClient());
      final res = await client
          .get(Uri.parse(
              'https://$_panelHostCn:$_panelPort/api/setup-state'))
          .timeout(const Duration(seconds: 90));
      expect(res.statusCode, 200);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      expect(body.containsKey('needs_setup'), isTrue);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('non-DNS errors are rethrown, not retried via DoH', () async {
      final inner = _CannedClient({});
      final client = DohFallbackClient(inner);
      // 404 is an HTTP answer, not a DNS failure: no fallback.
      final res = await client.get(
        Uri.parse('https://$_panelHost:$_panelPort/api/nope'),
      );
      expect(res.statusCode, 404);
      expect(inner.calls, 1);
    });
  });

  group('raw socket HTTP (local server)', () {
    late HttpServer server;

    setUpAll(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        if (req.uri.path == '/chunked') {
          // Chunked response (no Content-Length).
          req.response.headers.set('Content-Type', 'application/json');
          req.response.write('{"a":');
          await req.response.flush();
          req.response.write('1}');
          await req.response.close();
        } else if (req.uri.path == '/echo') {
          final body = await utf8.decoder.bind(req).join();
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({'got': body}));
          await req.response.close();
        } else {
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"ok": true}');
          await req.response.close();
        }
      });
    });

    tearDownAll(() async {
      await server.close(force: true);
    });

    test('fallback fetches a plain-HTTP local server (IP literal)',
        () async {
      final client = DohFallbackClient(_DnsFailingClient());
      final res = await client.get(
        Uri.parse('http://127.0.0.1:${server.port}/'),
      );
      expect(res.statusCode, 200);
      expect(jsonDecode(res.body)['ok'], true);
    });

    test('fallback reads a chunked response body', () async {
      final client = DohFallbackClient(_DnsFailingClient());
      final res = await client.get(
        Uri.parse('http://127.0.0.1:${server.port}/chunked'),
      );
      expect(res.statusCode, 200);
      expect(jsonDecode(res.body)['a'], 1);
    });

    test('fallback POST round-trips the request body', () async {
      final client = DohFallbackClient(_DnsFailingClient());
      final res = await client.post(
        Uri.parse('http://127.0.0.1:${server.port}/echo'),
        headers: {'Content-Type': 'application/json'},
        body: '{"x": 42}',
      );
      expect(res.statusCode, 200);
      expect(jsonDecode(res.body)['got'], '{"x": 42}');
    });
  });
}
