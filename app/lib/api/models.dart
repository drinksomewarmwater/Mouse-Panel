library;
/// Data models mirroring the Mouse Panel REST API
/// (api/mouse-panel-api.py). Field names follow the JSON the API returns.
/// All byte counts are raw bytes; the UI formats them as GB/MB.

/// The users list (/api/admin/users) returns raw SQLite INTEGERs (0/1) for
/// boolean columns (enabled, pw_set, allow_pw_change, allow_name_change),
/// while /api/me already converts them to real bools. Accept both, so a
/// strict `as bool?` cast never crashes the page again.
bool? parseApiBool(dynamic v) {
  if (v == null) return null;
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.toLowerCase();
    return s == '1' || s == 'true' || s == 'yes';
  }
  return null;
}

/// parse_disabled() returns a reason string ("over_limit") or null.
/// Any non-null value means the user is disabled on that server.
bool? parseDisabledFlag(dynamic v) {
  if (v == null) return null;
  if (v is bool) return v;
  return true;
}

/// Logged-in identity from GET /api/me.
class Me {
  final String username;
  final String role; // "admin" | "user"
  final bool enabled;
  final String? disabledReason;
  final bool allowPwChange;
  final bool allowNameChange;

  const Me({
    required this.username,
    required this.role,
    required this.enabled,
    this.disabledReason,
    required this.allowPwChange,
    required this.allowNameChange,
  });

  bool get isAdmin => role == 'admin';

  factory Me.fromJson(Map<String, dynamic> j) => Me(
        username: (j['username'] ?? '') as String,
        role: (j['role'] ?? 'user') as String,
        enabled: parseApiBool(j['enabled']) ?? true,
        disabledReason: j['disabled_reason'] as String?,
        allowPwChange: parseApiBool(j['allow_pw_change']) ?? true,
        allowNameChange: parseApiBool(j['allow_name_change']) ?? true,
      );
}

/// One subscription-conversion template from GET /api/config.
class SubconvertTemplate {
  final String key;
  final String label;
  final String url;
  const SubconvertTemplate({
    required this.key,
    required this.label,
    required this.url,
  });

  factory SubconvertTemplate.fromJson(Map<String, dynamic> j) =>
      SubconvertTemplate(
        key: (j['key'] ?? '') as String,
        label: (j['label'] ?? '') as String,
        url: (j['url'] ?? '') as String,
      );
}

/// Panel config from GET /api/config (public).
class PanelConfig {
  final String panelName;
  final String subconvertBackend;
  final String subconvertTemplate;
  final String subconvertCustomUrl;
  final bool subconvertUseShortLink;
  final List<SubconvertTemplate> subconvertTemplates;
  const PanelConfig({
    required this.panelName,
    this.subconvertBackend = '',
    this.subconvertTemplate = '',
    this.subconvertCustomUrl = '',
    this.subconvertUseShortLink = false,
    this.subconvertTemplates = const [],
  });

  factory PanelConfig.fromJson(Map<String, dynamic> j) => PanelConfig(
        panelName: (j['panel_name'] ?? '鼠鼠面板') as String,
        subconvertBackend: (j['subconvert_backend'] ?? '') as String,
        subconvertTemplate: (j['subconvert_template'] ?? '') as String,
        subconvertCustomUrl: (j['subconvert_custom_url'] ?? '') as String,
        subconvertUseShortLink:
            parseApiBool(j['subconvert_use_short_link']) ?? false,
        subconvertTemplates: ((j['subconvert_templates'] as List?) ?? [])
            .map((e) => SubconvertTemplate.fromJson(
                e as Map<String, dynamic>))
            .toList(),
      );
}

/// One server entry from GET /api/servers.
class ServerEntry {
  final String id;
  final String name;
  final String type; // "local" | "remote"
  final String? host;
  final int? port;
  final double? quotaGb;
  final bool hop;

  const ServerEntry({
    required this.id,
    required this.name,
    required this.type,
    this.host,
    this.port,
    this.quotaGb,
    this.hop = true,
  });

  bool get isLocal => type == 'local';

  factory ServerEntry.fromJson(Map<String, dynamic> j) => ServerEntry(
        id: (j['id'] ?? '') as String,
        name: (j['name'] ?? '') as String,
        type: (j['type'] ?? 'remote') as String,
        host: j['host'] as String?,
        port: (j['port'] as num?)?.toInt(),
        quotaGb: (j['quota_gb'] as num?)?.toDouble(),
        hop: parseApiBool(j['hop']) ?? true,
      );
}

/// Local server traffic + service state from GET /api/data (admin only).
/// Shape is written by api/mouse-panel-data.sh.
class LocalData {
  final String? updated;
  final String domain;
  final String panelDomain;
  final double? quotaGb;
  final String month;
  final num rx;
  final num tx;
  final String todayDate;
  final num todayRx;
  final num todayTx;
  final String nodeCertNotAfter;
  final int nodeCertDaysLeft;
  final String panelCertNotAfter;
  final int panelCertDaysLeft;
  final String singbox;
  final String hysteria;
  final double alertThresholdPct;
  final double disableThresholdPct;

  const LocalData({
    this.updated,
    required this.domain,
    required this.panelDomain,
    this.quotaGb,
    required this.month,
    required this.rx,
    required this.tx,
    required this.todayDate,
    required this.todayRx,
    required this.todayTx,
    required this.nodeCertNotAfter,
    required this.nodeCertDaysLeft,
    required this.panelCertNotAfter,
    required this.panelCertDaysLeft,
    required this.singbox,
    required this.hysteria,
    required this.alertThresholdPct,
    required this.disableThresholdPct,
  });

  num get monthTotal => rx + tx;
  num get todayTotal => todayRx + todayTx;

  factory LocalData.fromJson(Map<String, dynamic> j) {
    final traffic = (j['traffic'] as Map<String, dynamic>?) ?? {};
    final today = (traffic['today'] as Map<String, dynamic>?) ?? {};
    final certs = (j['certs'] as Map<String, dynamic>?) ?? {};
    final nodeCert = (certs['node'] as Map<String, dynamic>?) ?? {};
    final panelCert = (certs['panel'] as Map<String, dynamic>?) ?? {};
    final services = (j['services'] as Map<String, dynamic>?) ?? {};
    return LocalData(
      updated: j['updated'] as String?,
      domain: (j['domain'] ?? '') as String,
      panelDomain: (j['panel_domain'] ?? '') as String,
      quotaGb: (j['quota_gb'] as num?)?.toDouble(),
      month: (traffic['month'] ?? '') as String,
      rx: (traffic['rx'] as num?) ?? 0,
      tx: (traffic['tx'] as num?) ?? 0,
      todayDate: (today['date'] ?? '') as String,
      todayRx: (today['rx'] as num?) ?? 0,
      todayTx: (today['tx'] as num?) ?? 0,
      nodeCertNotAfter: (nodeCert['not_after'] ?? '') as String,
      nodeCertDaysLeft: (nodeCert['days_left'] as num?)?.toInt() ?? -1,
      panelCertNotAfter: (panelCert['not_after'] ?? '') as String,
      panelCertDaysLeft: (panelCert['days_left'] as num?)?.toInt() ?? -1,
      singbox: (services['sing-box'] ?? '') as String,
      hysteria: (services['hysteria-server'] ?? '') as String,
      alertThresholdPct:
          (j['alert_threshold_pct'] as num?)?.toDouble() ?? 80,
      disableThresholdPct:
          (j['disable_threshold_pct'] as num?)?.toDouble() ?? 95,
    );
  }
}

/// Remote server status from GET /api/remote/{id}/status (or /api/d1/status).
class RemoteStatus {
  final String domain;
  final String singbox; // "active" | "inactive"
  final String hysteria; // "active" | "inactive"
  final Map<String, dynamic> traffic;
  final Map<String, dynamic> today;
  final String month;
  final Map<String, dynamic> cert;
  final double? quotaGb;
  final double alertThresholdPct;
  final double disableThresholdPct;

  const RemoteStatus({
    required this.domain,
    required this.singbox,
    required this.hysteria,
    required this.traffic,
    required this.today,
    required this.month,
    required this.cert,
    this.quotaGb,
    required this.alertThresholdPct,
    required this.disableThresholdPct,
  });

  num get monthRx => (traffic['rx'] as num?) ?? 0;
  num get monthTx => (traffic['tx'] as num?) ?? 0;
  num get monthTotal => monthRx + monthTx;
  num get todayRx => (today['rx'] as num?) ?? 0;
  num get todayTx => (today['tx'] as num?) ?? 0;
  num get todayTotal => todayRx + todayTx;
  int get certDaysLeft => (cert['days_left'] as num?)?.toInt() ?? -1;
  String get certNotAfter => (cert['not_after'] ?? '') as String;

  factory RemoteStatus.fromJson(Map<String, dynamic> j) => RemoteStatus(
        domain: (j['domain'] ?? '') as String,
        singbox: (j['singbox'] ?? '') as String,
        hysteria: (j['hysteria'] ?? '') as String,
        traffic: (j['traffic'] as Map<String, dynamic>?) ?? {},
        today: (j['today'] as Map<String, dynamic>?) ?? {},
        month: (j['month'] ?? '') as String,
        cert: (j['cert'] as Map<String, dynamic>?) ?? {},
        quotaGb: (j['quota_gb'] as num?)?.toDouble(),
        alertThresholdPct:
            (j['alert_threshold_pct'] as num?)?.toDouble() ?? 80,
        disableThresholdPct:
            (j['disable_threshold_pct'] as num?)?.toDouble() ?? 95,
      );
}

/// Admin node links from GET /api/links (local) or /api/remote/{id}/links.
class NodeLinks {
  final String? vless;
  final String? hy2;

  const NodeLinks({this.vless, this.hy2});

  factory NodeLinks.fromJson(Map<String, dynamic> j) => NodeLinks(
        vless: j['vless'] as String?,
        hy2: j['hy2'] as String?,
      );
}

/// One per-server link pair for a regular user (GET /api/user/links).
class UserServerLink {
  final String id;
  final String name;
  final String? link; // HY2 link
  final String? vlessLink;
  final bool? disabled;

  const UserServerLink({
    required this.id,
    required this.name,
    this.link,
    this.vlessLink,
    this.disabled,
  });

  factory UserServerLink.fromJson(Map<String, dynamic> j) =>
      UserServerLink(
        id: (j['id'] ?? '') as String,
        name: (j['name'] ?? '') as String,
        link: j['link'] as String?,
        vlessLink: j['vless_link'] as String?,
        disabled: parseDisabledFlag(j['disabled']),
      );
}

/// Per-server usage breakdown inside user_usage().
class ServerUsage {
  final num monthTx;
  final num monthRx;
  final num monthTotal;
  final num todayTx;
  final num todayRx;
  final num todayTotal;

  const ServerUsage({
    required this.monthTx,
    required this.monthRx,
    required this.monthTotal,
    required this.todayTx,
    required this.todayRx,
    required this.todayTotal,
  });

  factory ServerUsage.fromJson(Map<String, dynamic> j) => ServerUsage(
        monthTx: (j['month_tx'] as num?) ?? 0,
        monthRx: (j['month_rx'] as num?) ?? 0,
        monthTotal: (j['month_total'] as num?) ?? 0,
        todayTx: (j['today_tx'] as num?) ?? 0,
        todayRx: (j['today_rx'] as num?) ?? 0,
        todayTotal: (j['today_total'] as num?) ?? 0,
      );
}

/// Monthly + today traffic for one user (GET /api/user/usage,
/// and merged into each entry of GET /api/admin/users).
class UserUsage {
  final String month;
  final num monthTx;
  final num monthRx;
  final num monthTotal;
  final String today;
  final num todayTx;
  final num todayRx;
  final num todayTotal;
  final Map<String, ServerUsage> servers;

  const UserUsage({
    required this.month,
    required this.monthTx,
    required this.monthRx,
    required this.monthTotal,
    required this.today,
    required this.todayTx,
    required this.todayRx,
    required this.todayTotal,
    required this.servers,
  });

  factory UserUsage.fromJson(Map<String, dynamic> j) {
    final servers = <String, ServerUsage>{};
    final raw = (j['servers'] as Map<String, dynamic>?) ?? {};
    raw.forEach((k, v) {
      if (v is Map<String, dynamic>) {
        servers[k] = ServerUsage.fromJson(v);
      }
    });
    return UserUsage(
      month: (j['month'] ?? '') as String,
      monthTx: (j['month_tx'] as num?) ?? 0,
      monthRx: (j['month_rx'] as num?) ?? 0,
      monthTotal: (j['month_total'] as num?) ?? 0,
      today: (j['today'] ?? '') as String,
      todayTx: (j['today_tx'] as num?) ?? 0,
      todayRx: (j['today_rx'] as num?) ?? 0,
      todayTotal: (j['today_total'] as num?) ?? 0,
      servers: servers,
    );
  }
}

/// One user row from GET /api/admin/users (usage merged in).
class PanelUser {
  final int? id;
  final String username;
  final String role; // "admin" | "user"
  final double? limitGb; // legacy single limit
  final Map<String, double?> limits; // per-server GB, null = unlimited
  final Map<String, bool?> disabled; // per-server over-limit flags
  final bool enabled;
  final String? disabledReason;
  final String? createdAt;
  final bool pwSet;
  final String? vlessUuid;
  final int? vlessPort;
  final bool allowPwChange;
  final bool allowNameChange;
  final int? expiresAt; // Unix seconds, null = permanent
  final UserUsage? usage;

  const PanelUser({
    this.id,
    required this.username,
    required this.role,
    this.limitGb,
    required this.limits,
    required this.disabled,
    required this.enabled,
    this.disabledReason,
    this.createdAt,
    required this.pwSet,
    this.vlessUuid,
    this.vlessPort,
    required this.allowPwChange,
    required this.allowNameChange,
    this.expiresAt,
    this.usage,
  });

  bool get isAdmin => role == 'admin';

  /// True when this user is over the limit on every server that has one.
  double? limitFor(String serverId) => limits[serverId];

  factory PanelUser.fromJson(Map<String, dynamic> j) {
    final limits = <String, double?>{};
    final rawLimits = (j['limits'] as Map<String, dynamic>?) ?? {};
    rawLimits.forEach((k, v) {
      limits[k] = (v as num?)?.toDouble();
    });
    final disabled = <String, bool?>{};
    final rawDisabled = (j['disabled'] as Map<String, dynamic>?) ?? {};
    rawDisabled.forEach((k, v) {
      disabled[k] = parseDisabledFlag(v);
    });
    UserUsage? usage;
    if (j['month_total'] != null || j['today_total'] != null) {
      usage = UserUsage.fromJson(j);
    }
    return PanelUser(
      id: (j['id'] as num?)?.toInt(),
      username: (j['username'] ?? '') as String,
      role: (j['role'] ?? 'user') as String,
      limitGb: (j['limit_gb'] as num?)?.toDouble(),
      limits: limits,
      disabled: disabled,
      enabled: parseApiBool(j['enabled']) ?? true,
      disabledReason: j['disabled_reason'] as String?,
      createdAt: j['created_at'] as String?,
      pwSet: parseApiBool(j['pw_set']) ?? false,
      vlessUuid: j['vless_uuid'] as String?,
      vlessPort: (j['vless_port'] as num?)?.toInt(),
      allowPwChange: parseApiBool(j['allow_pw_change']) ?? true,
      allowNameChange: parseApiBool(j['allow_name_change']) ?? true,
      expiresAt: (j['expires_at'] as num?)?.toInt(),
      usage: usage,
    );
  }
}

/// Alert / Telegram settings from GET /api/alerts (admin only).
class AlertsConfig {
  final bool telegramConfigured;
  final String telegramBotTokenMasked;
  final String telegramChatId;
  final double alertThresholdPct;
  final double disableThresholdPct;
  final Map<String, dynamic> alertSentMonth;
  final Map<String, dynamic> disabledMonth;

  const AlertsConfig({
    required this.telegramConfigured,
    required this.telegramBotTokenMasked,
    required this.telegramChatId,
    required this.alertThresholdPct,
    required this.disableThresholdPct,
    required this.alertSentMonth,
    required this.disabledMonth,
  });

  factory AlertsConfig.fromJson(Map<String, dynamic> j) => AlertsConfig(
        telegramConfigured: parseApiBool(j['telegram_configured']) ?? false,
        telegramBotTokenMasked:
            (j['telegram_bot_token_masked'] ?? '') as String,
        telegramChatId: (j['telegram_chat_id'] ?? '') as String,
        alertThresholdPct:
            (j['alert_threshold_pct'] as num?)?.toDouble() ?? 80,
        disableThresholdPct:
            (j['disable_threshold_pct'] as num?)?.toDouble() ?? 95,
        alertSentMonth:
            (j['alert_sent_month'] as Map<String, dynamic>?) ?? {},
        disabledMonth:
            (j['disabled_month'] as Map<String, dynamic>?) ?? {},
      );
}

/// A playlist track from GET /api/music.
class MusicTrack {
  final String id;
  final String name;
  final String artist;
  final String file;

  const MusicTrack({
    required this.id,
    required this.name,
    required this.artist,
    required this.file,
  });

  factory MusicTrack.fromJson(Map<String, dynamic> j) => MusicTrack(
        id: (j['id'] ?? '') as String,
        name: (j['name'] ?? '') as String,
        artist: (j['artist'] ?? '') as String,
        file: (j['file'] ?? '') as String,
      );
}

/// Format a byte count as GB/MB with one decimal, like the web panel.
String formatBytes(num bytes) {
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  if (bytes >= gb) {
    return '${(bytes / gb).toStringAsFixed(1)} GB';
  }
  if (bytes >= mb) {
    return '${(bytes / mb).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}

/// Usage as a percentage of a GB quota; null when there is no quota.
double? usagePct(num usedBytes, double? quotaGb) {
  if (quotaGb == null || quotaGb <= 0) return null;
  return (usedBytes / (quotaGb * 1024 * 1024 * 1024)) * 100;
}
