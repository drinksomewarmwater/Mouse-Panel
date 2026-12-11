import 'dart:convert';

import 'package:http/http.dart' as http;

import 'doh_client.dart';
import 'models.dart';
import 'punycode.dart';

/// Thrown when the panel answers with an error status or an error body.
class PanelException implements Exception {
  final String message;
  final int? statusCode;

  const PanelException(this.message, [this.statusCode]);

  @override
  String toString() => message;
}

/// HTTP client for one Mouse Panel deployment.
///
/// The panel base URL is supplied by the user on the login screen
/// (e.g. https://panel.example.com:8443) and is never hardcoded.
/// Auth is the panel's signed session cookie (`panel_session`,
/// HttpOnly, 30 days), issued by POST /api/login and sent back on
/// every request. The cookie value is kept in memory here and
/// persisted by [SessionStore]; the password is never stored.
class PanelApi {
  final String baseUrl;
  final http.Client _client;
  String? _cookie;

  /// Default client is [DohFallbackClient]: the normal system-DNS path
  /// first, with a DNS-over-HTTPS fallback when the phone's system DNS
  /// cannot resolve the panel domain (blocked free domain / carrier
  /// DNS) while the browser on the same phone works. A test client can
  /// still be injected.
  PanelApi(this.baseUrl, {http.Client? client})
      : _client = client ?? DohFallbackClient();

  /// Normalized base URL without a trailing slash. A non-ASCII
  /// hostname (e.g. a Chinese panel domain saved before the IDN fix)
  /// is converted to punycode here, so restored sessions keep working.
  String get origin => normalizePanelUrl(baseUrl);

  /// Restore a previously saved session cookie (from secure storage).
  void restoreCookie(String? cookie) {
    _cookie = cookie;
  }

  /// Current session cookie, for persisting after login.
  String? get sessionCookie => _cookie;

  bool get hasSession => _cookie != null && _cookie!.isNotEmpty;

  void clearSession() {
    _cookie = null;
  }

  void dispose() {
    _client.close();
  }

  Map<String, String> _headers({bool json = false}) {
    final h = <String, String>{
      'Cache-Control': 'no-store',
    };
    if (json) h['Content-Type'] = 'application/json';
    if (hasSession) h['Cookie'] = 'panel_session=$_cookie';
    return h;
  }

  /// Pull the panel_session cookie out of a Set-Cookie header.
  String? _captureCookie(http.Response res) {
    final setCookie = res.headers['set-cookie'];
    if (setCookie == null) return null;
    for (final part in setCookie.split(',')) {
      final m = RegExp(r'panel_session=([^;]+)').firstMatch(part);
      if (m != null) return m.group(1);
    }
    return null;
  }

  dynamic _decode(http.Response res) {
    if (res.body.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(res.body);
    if (decoded is Map<String, dynamic>) {
      if (res.statusCode >= 400) {
        throw PanelException(
          (decoded['error'] ?? '请求失败 (${res.statusCode})') as String,
          res.statusCode,
        );
      }
      return decoded;
    }
    return decoded;
  }

  Future<Map<String, dynamic>> _getJson(String path) async {
    final res = await _client
        .get(Uri.parse('$origin$path'), headers: _headers())
        .timeout(const Duration(seconds: 30));
    return _decode(res) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _postJson(
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final res = await _client
        .post(
          Uri.parse('$origin$path'),
          headers: _headers(json: true),
          body: body == null ? null : jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));
    final captured = _captureCookie(res);
    if (captured != null) _cookie = captured;
    return _decode(res) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _putJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    final res = await _client
        .put(
          Uri.parse('$origin$path'),
          headers: _headers(json: true),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));
    return _decode(res) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _delete(String path) async {
    final res = await _client
        .delete(Uri.parse('$origin$path'), headers: _headers())
        .timeout(const Duration(seconds: 30));
    return _decode(res) as Map<String, dynamic>;
  }

  // ---- public (no login) ----

  /// GET /api/setup-state — only reveals whether an admin exists yet.
  Future<bool> needsSetup() async {
    final j = await _getJson('/api/setup-state');
    return parseApiBool(j['needs_setup']) ?? false;
  }

  /// GET /api/config — panel name (public).
  Future<PanelConfig> config() async {
    return PanelConfig.fromJson(await _getJson('/api/config'));
  }

  // ---- auth ----

  /// POST /api/login — returns the logged-in identity; the session
  /// cookie is captured from Set-Cookie automatically.
  /// Returns a map with keys username/role, or throws PanelException
  /// with needs_setup when the account has no password yet.
  Future<Me> login(String username, String password) async {
    await _postJson('/api/login', {
      'username': username,
      'password': password,
    });
    // The login response carries username + role; fetch the full
    // identity so the UI knows enabled/allow_* flags.
    return me();
  }

  /// POST /api/logout — clears the server-side cookie too.
  Future<void> logout() async {
    try {
      await _postJson('/api/logout');
    } finally {
      clearSession();
    }
  }

  /// GET /api/me — null when not logged in (401).
  Future<Me?> tryMe() async {
    try {
      return await me();
    } on PanelException catch (e) {
      if (e.statusCode == 401) return null;
      rethrow;
    }
  }

  /// GET /api/me.
  Future<Me> me() async {
    return Me.fromJson(await _getJson('/api/me'));
  }

  // ---- admin: dashboard ----

  /// GET /api/data — local server traffic + services + certs.
  Future<LocalData> localData() async {
    return LocalData.fromJson(await _getJson('/api/data'));
  }

  /// GET /api/links — local admin node links.
  Future<NodeLinks> localLinks() async {
    return NodeLinks.fromJson(await _getJson('/api/links'));
  }

  /// GET /api/servers — server list (local + remotes).
  Future<List<ServerEntry>> servers() async {
    final j = await _getJson('/api/servers');
    final raw = (j['servers'] as List?) ?? [];
    return raw
        .map((e) => ServerEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// GET /api/remote/{id}/status — one remote server's status.
  Future<RemoteStatus> remoteStatus(String serverId) async {
    return RemoteStatus.fromJson(
      await _getJson('/api/remote/$serverId/status'),
    );
  }

  /// GET /api/remote/{id}/links — one remote server's admin links.
  Future<NodeLinks> remoteLinks(String serverId) async {
    return NodeLinks.fromJson(
      await _getJson('/api/remote/$serverId/links'),
    );
  }

  /// GET /api/d1/status + GET /api/d1/links — first remote server
  /// (backwards-compatible aliases kept by the API).
  Future<RemoteStatus> firstRemoteStatus() async {
    return RemoteStatus.fromJson(await _getJson('/api/d1/status'));
  }

  Future<NodeLinks> firstRemoteLinks() async {
    return NodeLinks.fromJson(await _getJson('/api/d1/links'));
  }

  /// GET /api/alerts — Telegram alert settings + per-server status.
  Future<AlertsConfig> alerts() async {
    return AlertsConfig.fromJson(await _getJson('/api/alerts'));
  }

  // ---- admin: rotate ----

  /// POST /api/rotate?node=vless|hy2 — rotate the local admin links.
  Future<Map<String, dynamic>> rotateLocal(String node) async {
    return _postJson('/api/rotate?node=$node');
  }

  /// POST /api/remote/{id}/rotate?node=vless|hy2.
  Future<Map<String, dynamic>> rotateRemote(
    String serverId,
    String node,
  ) async {
    return _postJson('/api/remote/$serverId/rotate?node=$node');
  }

  /// POST /api/d1/rotate?node=vless|hy2.
  Future<Map<String, dynamic>> rotateFirstRemote(String node) async {
    return _postJson('/api/d1/rotate?node=$node');
  }

  // ---- admin: users ----

  /// GET /api/admin/users — all users with usage merged in.
  Future<List<PanelUser>> users() async {
    final j = await _getJson('/api/admin/users');
    final raw = (j['users'] as List?) ?? [];
    return raw
        .map((e) => PanelUser.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// POST /api/admin/users — create a user. Returns the one-time
  /// setup token the new user enters to set their own password.
  /// [limits] is {serverId: GB} with null = unlimited; pass an empty
  /// map for no limits. [expiresAt] is a Unix timestamp or null.
  Future<String> createUser(
    String username, {
    Map<String, double?> limits = const {},
    int? expiresAt,
  }) async {
    final body = <String, dynamic>{
      'username': username,
      if (limits.isNotEmpty) 'limits': limits,
      if (expiresAt != null) 'expires_at': expiresAt,
    };
    final j = await _postJson('/api/admin/users', body);
    return (j['setup_token'] ?? '') as String;
  }

  /// DELETE /api/admin/users/{username}.
  Future<void> deleteUser(String username) async {
    await _delete('/api/admin/users/${Uri.encodeComponent(username)}');
  }

  /// GET /api/admin/users/{username}/sub — that user's subscription URL.
  Future<String> userSubUrl(String username) async {
    final j = await _getJson(
      '/api/admin/users/${Uri.encodeComponent(username)}/sub',
    );
    return (j['sub_url'] ?? '') as String;
  }

  /// GET /api/admin/users/{username}/rotate — rotate one user's
  /// HY2 password + VLESS UUID + subscription token (login password
  /// unchanged).
  Future<void> rotateUser(String username) async {
    await _getJson(
      '/api/admin/users/${Uri.encodeComponent(username)}/rotate',
    );
  }

  /// POST /api/admin/users/{username}/password — set a user's password
  /// (also their HY2 password) and/or the allow_pw_change toggle.
  Future<void> setUserPassword(
    String username,
    String password, {
    bool? allowPwChange,
  }) async {
    final body = <String, dynamic>{'password': password};
    if (allowPwChange != null) {
      body['allow_pw_change'] = allowPwChange;
    }
    await _postJson(
      '/api/admin/users/${Uri.encodeComponent(username)}/password',
      body,
    );
  }

  /// POST /api/admin/users/{username}/password with an empty password
  /// flips only the allow_pw_change toggle.
  Future<void> setUserAllowPwChange(
    String username,
    bool allow,
  ) async {
    await _postJson(
      '/api/admin/users/${Uri.encodeComponent(username)}/password',
      {'password': '', 'allow_pw_change': allow},
    );
  }

  /// POST /api/admin/users/{username}/limit — per-server GB limits
  /// ({serverId: GB}, null = unlimited) or legacy limit_gb.
  Future<void> setUserLimits(
    String username,
    Map<String, double?> limits,
  ) async {
    await _postJson(
      '/api/admin/users/${Uri.encodeComponent(username)}/limit',
      {'limits': limits},
    );
  }

  /// POST /api/admin/users/{username}/expiry — Unix timestamp or null
  /// for permanent.
  Future<void> setUserExpiry(String username, int? expiresAt) async {
    await _postJson(
      '/api/admin/users/${Uri.encodeComponent(username)}/expiry',
      {'expires_at': expiresAt},
    );
  }

  /// POST /api/admin/users/{username}/enable — {enabled: bool}.
  /// Returns expiry_cleared when re-enabling cleared a past expiry.
  Future<bool> setUserEnabled(String username, bool enabled) async {
    final j = await _postJson(
      '/api/admin/users/${Uri.encodeComponent(username)}/enable',
      {'enabled': enabled},
    );
    return parseApiBool(j['expiry_cleared']) ?? false;
  }

  /// POST /api/admin/users/{username}/rename — {new_username}.
  Future<String> renameUser(String username, String newUsername) async {
    final j = await _postJson(
      '/api/admin/users/${Uri.encodeComponent(username)}/rename',
      {'new_username': newUsername},
    );
    return (j['username'] ?? newUsername) as String;
  }

  /// POST /api/admin/users/{username}/rename with an empty new name
  /// flips only the allow_name_change toggle.
  Future<void> setUserAllowNameChange(
    String username,
    bool allow,
  ) async {
    await _postJson(
      '/api/admin/users/${Uri.encodeComponent(username)}/rename',
      {'new_username': '', 'allow_name_change': allow},
    );
  }

  /// POST /api/admin/password — change the admin's own panel password.
  Future<void> setAdminPassword(String password) async {
    await _postJson('/api/admin/password', {'password': password});
  }

  /// POST /api/config — rename the panel (1-32 chars).
  Future<void> setPanelName(String name) async {
    await _postJson('/api/config', {'panel_name': name});
  }

  /// POST /api/config — subscription conversion settings (admin only).
  /// Only the subconvert_* fields are sent; the server merges them so
  /// other settings (e.g. panel name) are not wiped.
  Future<void> setSubconvert({
    required String backend,
    required String template,
    required String customUrl,
    required bool useShortLink,
  }) async {
    await _postJson('/api/config', {
      'subconvert_backend': backend,
      'subconvert_template': template,
      'subconvert_custom_url': customUrl,
      'subconvert_use_short_link': useShortLink,
    });
  }

  /// POST /api/alerts — Telegram thresholds + chat settings.
  Future<void> setAlerts({
    required double alertThresholdPct,
    required double disableThresholdPct,
    String? telegramChatId,
    String? telegramBotToken,
  }) async {
    await _postJson('/api/alerts', {
      'alert_threshold_pct': alertThresholdPct,
      'disable_threshold_pct': disableThresholdPct,
      if (telegramChatId != null) 'telegram_chat_id': telegramChatId,
      if (telegramBotToken != null && telegramBotToken.isNotEmpty)
        'telegram_bot_token': telegramBotToken,
    });
  }

  /// POST /api/alerts/test — send a test Telegram message.
  Future<void> testAlerts() async {
    await _postJson('/api/alerts/test');
  }

  /// DELETE /api/alerts — clear Telegram settings.
  Future<void> clearAlerts() async {
    await _delete('/api/alerts');
  }

  /// GET /api/admin/logs?all=1 — admin runtime log export (plain text).
  Future<String> adminLogs({bool all = false}) async {
    final res = await _client
        .get(
          Uri.parse('$origin/api/admin/logs?all=${all ? 1 : 0}'),
          headers: _headers(),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode >= 400) {
      throw PanelException('导出日志失败 (${res.statusCode})', res.statusCode);
    }
    return res.body;
  }

  // ---- regular user: self service ----

  /// GET /api/user/links — own per-server node links.
  /// Response is a map; the per-server list is under "servers"
  /// (each entry: id, name, link [HY2], vless_link, disabled).
  /// Legacy flat fields d2/d1/vless_d2/vless_d1 are also present.
  Future<List<UserServerLink>> myLinks() async {
    final j = await _getJson('/api/user/links');
    final raw = (j['servers'] as List?) ?? [];
    return raw
        .map((e) => UserServerLink.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// GET /api/user/usage — own monthly + today traffic.
  Future<UserUsage> myUsage() async {
    return UserUsage.fromJson(await _getJson('/api/user/usage'));
  }

  /// GET /api/user/sub — own subscription URL.
  Future<String> mySubUrl() async {
    final j = await _getJson('/api/user/sub');
    return (j['sub_url'] ?? '') as String;
  }

  /// POST /api/user/password — change own password (also HY2 password).
  Future<void> changeMyPassword(
    String currentPassword,
    String newPassword,
  ) async {
    await _postJson('/api/user/password', {
      'current_password': currentPassword,
      'new_password': newPassword,
    });
  }

  /// POST /api/user/rename — rename self; returns the new username.
  Future<String> renameMe(String newUsername) async {
    final j = await _postJson('/api/user/rename', {
      'new_username': newUsername,
    });
    return (j['username'] ?? newUsername) as String;
  }

  // ---- first-run setup ----

  /// POST /api/setup — first password for a user created by the admin
  /// (one-time setup token).
  Future<Me> setupAccount(
    String username,
    String token,
    String password,
  ) async {
    await _postJson('/api/setup', {
      'username': username,
      'token': token,
      'password': password,
    });
    return me();
  }

  /// POST /api/admin/setup — create the first admin (only works while
  /// no admin exists).
  Future<Me> setupAdmin(String username, String password) async {
    await _postJson('/api/admin/setup', {
      'username': username,
      'password': password,
    });
    return me();
  }

  // ---- servers (admin) ----

  /// POST /api/servers — add a remote server.
  Future<String> addServer({
    required String name,
    required String host,
    required int port,
    double? quotaGb,
  }) async {
    final body = <String, dynamic>{
      'name': name,
      'host': host,
      'port': port,
      if (quotaGb != null) 'quota_gb': quotaGb,
    };
    final j = await _postJson('/api/servers', body);
    return (j['id'] ?? '') as String;
  }

  /// PUT /api/servers/{id} — rename / quota / hop toggle.
  Future<void> updateServer(
    String id, {
    required String name,
    double? quotaGb,
    bool quotaGiven = false,
    bool? hop,
    String? host,
  }) async {
    final body = <String, dynamic>{'name': name};
    if (quotaGiven) body['quota_gb'] = quotaGb;
    if (hop != null) body['hop'] = hop;
    if (host != null) body['host'] = host;
    await _putJson('/api/servers/${Uri.encodeComponent(id)}', body);
  }

  /// DELETE /api/servers/{id} — the local server cannot be deleted.
  Future<void> deleteServer(String id) async {
    await _delete('/api/servers/${Uri.encodeComponent(id)}');
  }

  // ---- music (per-user playlist) ----

  /// GET /api/music — own playlist.
  Future<List<MusicTrack>> music() async {
    final j = await _getJson('/api/music');
    final raw = (j['tracks'] as List?) ?? [];
    return raw
        .map((e) => MusicTrack.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
