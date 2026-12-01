/// IDNA (punycode) support for panel URLs.
///
/// Dart's `Uri.parse` does NOT convert internationalized domain names
/// (IDN) to ASCII (punycode) — it percent-encodes the non-ASCII bytes
/// in the host instead. So when the user types a Chinese panel domain
/// such as `tz.多喝热水.de5.net`, `Uri.parse` produces the host
/// `tz.%E5%A4%9A...de5.net`, and `InternetAddress.lookup` on that
/// fails with "Failed host lookup". Browsers convert IDN to punycode
/// automatically, which is why the same domain opens fine in Chrome
/// while the app cannot log in — the bug is in the app's URL handling,
/// not in the network DNS.
///
/// This file vendors a small pure-Dart RFC 3492 punycode encoder and
/// applies it to the hostname of any panel URL before the URL is used.
/// No new pub dependency: the encoder is dependency-free and only the
/// hostname is touched — scheme, port, path, query and fragment are
/// preserved, and pure-ASCII hosts are returned unchanged.
library;

/// RFC 3492 punycode parameters.
const int _base = 36;
const int _tmin = 1;
const int _tmax = 26;
const int _skew = 38;
const int _damp = 700;
const int _initialBias = 72;
const int _initialN = 128;
const int _delimiter = 0x2D; // '-'.

int _adapt(int delta, int numPoints, bool firstTime) {
  delta = firstTime ? delta ~/ _damp : delta ~/ 2;
  delta += delta ~/ numPoints;
  var k = 0;
  while (delta > ((_base - _tmin) * _tmax) ~/ 2) {
    delta ~/= _base - _tmin;
    k += _base;
  }
  return k + (((_base - _tmin + 1) * delta) ~/ (delta + _skew));
}

/// Maps a punycode digit value (0-35) to its basic code unit:
/// 0-25 -> 'a'-'z', 26-35 -> '0'-'9'.
int _digitToBasic(int d) {
  if (d < 26) return 0x61 + d;
  return 0x30 + d - 26;
}

/// Encodes one label's Unicode code points to punycode (without the
/// `xn--` prefix). The label must contain at least one non-ASCII code
/// point; pure-ASCII labels never reach this function (see
/// [toAsciiHost]).
String _punycodeEncode(List<int> input) {
  final output = <int>[];
  var n = _initialN;
  var delta = 0;
  var bias = _initialBias;
  // Copy the basic (ASCII) code points, in order.
  for (final c in input) {
    if (c < 0x80) output.add(c);
  }
  final b = output.length;
  var h = b;
  // Delimiter after the basic part, only when there is a basic part.
  if (b > 0) output.add(_delimiter);
  while (h < input.length) {
    // Smallest code point >= n.
    var m = 0x7FFFFFFF;
    for (final c in input) {
      if (c >= n && c < m) m = c;
    }
    delta += (m - n) * (h + 1);
    n = m;
    for (final c in input) {
      if (c < n) {
        delta += 1;
      } else if (c == n) {
        var q = delta;
        var k = _base;
        while (true) {
          final t =
              k <= bias ? _tmin : (k >= bias + _tmax ? _tmax : k - bias);
          if (q < t) break;
          output.add(_digitToBasic(t + (q - t) % (_base - t)));
          q = (q - t) ~/ (_base - t);
          k += _base;
        }
        output.add(_digitToBasic(q));
        bias = _adapt(delta, h + 1, h == b);
        delta = 0;
        h += 1;
      }
    }
    delta += 1;
    n += 1;
  }
  return String.fromCharCodes(output);
}

/// Converts a hostname to ASCII (IDNA ToASCII): every label containing
/// non-ASCII characters is replaced by its `xn--` punycode form.
/// Pure-ASCII hosts (including IPv4 literals and hosts that are
/// already punycode) are returned unchanged apart from lowercasing.
/// A single trailing dot (FQDN root) is dropped.
String toAsciiHost(String host) {
  var h = host.toLowerCase();
  if (h.endsWith('.')) h = h.substring(0, h.length - 1);
  final labels = h.split('.');
  var changed = false;
  final out = <String>[];
  for (final label in labels) {
    if (label.isEmpty) {
      out.add(label);
      continue;
    }
    var ascii = true;
    for (final c in label.codeUnits) {
      if (c >= 0x80) {
        ascii = false;
        break;
      }
    }
    if (ascii) {
      out.add(label);
    } else {
      out.add('xn--${_punycodeEncode(label.runes.toList())}');
      changed = true;
    }
  }
  return changed ? out.join('.') : h;
}

/// Normalizes a user-typed panel URL into a usable base URL: adds
/// `https://` when no scheme is given, strips trailing slashes, and
/// converts a non-ASCII (internationalized) hostname to punycode so
/// `Uri.parse` + `InternetAddress.lookup` work. Idempotent: running it
/// on an already-normalized URL returns the same string. IPv6 literals
/// (`[::1]`) and pure-ASCII hosts are left untouched.
String normalizePanelUrl(String raw) {
  var u = raw.trim();
  if (!u.contains('://')) {
    u = 'https://$u';
  }
  while (u.endsWith('/')) {
    u = u.substring(0, u.length - 1);
  }
  final schemeEnd = u.indexOf('://');
  if (schemeEnd < 0) return u;
  final authStart = schemeEnd + 3;
  // Authority ends at the first '/', '?' or '#'.
  var authEnd = u.length;
  for (var i = authStart; i < u.length; i++) {
    final c = u[i];
    if (c == '/' || c == '?' || c == '#') {
      authEnd = i;
      break;
    }
  }
  final authority = u.substring(authStart, authEnd);
  final rest = u.substring(authEnd);
  // Split off userinfo (user:pass@) if present.
  var hostPort = authority;
  var userInfo = '';
  final at = authority.lastIndexOf('@');
  if (at >= 0) {
    userInfo = authority.substring(0, at + 1);
    hostPort = authority.substring(at + 1);
  }
  // IPv6 literal: no punycode conversion for IP literals.
  if (hostPort.startsWith('[')) return u;
  var host = hostPort;
  var port = '';
  final colon = hostPort.lastIndexOf(':');
  if (colon >= 0) {
    final after = hostPort.substring(colon + 1);
    if (after.isNotEmpty && int.tryParse(after) != null) {
      host = hostPort.substring(0, colon);
      port = hostPort.substring(colon);
    }
  }
  final asciiHost = toAsciiHost(host);
  if (asciiHost == host) return u;
  final scheme = u.substring(0, schemeEnd + 3);
  return '$scheme$userInfo$asciiHost$port$rest';
}
