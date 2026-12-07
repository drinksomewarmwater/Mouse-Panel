import 'package:flutter/material.dart';

import '../api/models.dart';
import 'panel_theme.dart';

/// A traffic card for one server: month usage vs quota, today usage,
/// service state and certificate expiry.
///
/// Styled after the web panel's server card: h2 title + service
/// badges, `.stat` boxes (本月合计 / 月度额度 / 入站 / 出站,
/// 今日入站 / 今日出站 / 今日合计), an 8px usage bar, hint lines.
class TrafficCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final num monthRx;
  final num monthTx;
  final double? quotaGb;
  final num todayRx;
  final num todayTx;
  final String monthLabel;
  final String todayLabel;
  final String singboxState;
  final String hysteriaState;
  final String certNotAfter;
  final int certDaysLeft;
  final double alertThresholdPct;
  final double disableThresholdPct;
  final String? updated;

  const TrafficCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.monthRx,
    required this.monthTx,
    required this.quotaGb,
    required this.todayRx,
    required this.todayTx,
    required this.monthLabel,
    required this.todayLabel,
    required this.singboxState,
    required this.hysteriaState,
    required this.certNotAfter,
    required this.certDaysLeft,
    required this.alertThresholdPct,
    required this.disableThresholdPct,
    this.updated,
  });

  num get monthUsedBytes => monthRx + monthTx;
  num get todayUsedBytes => todayRx + todayTx;

  /// Build from GET /api/data (local server).
  factory TrafficCard.fromLocal(LocalData d, String title) {
    return TrafficCard(
      title: title,
      subtitle: d.domain,
      monthRx: d.rx,
      monthTx: d.tx,
      quotaGb: d.quotaGb,
      todayRx: d.todayRx,
      todayTx: d.todayTx,
      monthLabel: d.month,
      todayLabel: d.todayDate,
      singboxState: d.singbox,
      hysteriaState: d.hysteria,
      certNotAfter: d.nodeCertNotAfter,
      certDaysLeft: d.nodeCertDaysLeft,
      alertThresholdPct: d.alertThresholdPct,
      disableThresholdPct: d.disableThresholdPct,
      updated: d.updated,
    );
  }

  /// Build from GET /api/remote/{id}/status.
  factory TrafficCard.fromRemote(RemoteStatus s, String title) {
    return TrafficCard(
      title: title,
      subtitle: s.domain,
      monthRx: s.monthRx,
      monthTx: s.monthTx,
      quotaGb: s.quotaGb,
      todayRx: s.todayRx,
      todayTx: s.todayTx,
      monthLabel: s.month,
      todayLabel: '',
      singboxState: s.singbox,
      hysteriaState: s.hysteria,
      certNotAfter: s.certNotAfter,
      certDaysLeft: s.certDaysLeft,
      alertThresholdPct: s.alertThresholdPct,
      disableThresholdPct: s.disableThresholdPct,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pct = usagePct(monthUsedBytes, quotaGb);
    final overAlert = pct != null && pct >= alertThresholdPct;
    final overDisable = pct != null && pct >= disableThresholdPct;
    final barColor = overDisable
        ? PanelColors.bad
        : overAlert
            ? PanelColors.warn
            : PanelColors.accent;
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: PanelColors.text,
                  ),
                ),
              ),
              PanelBadge(
                label: 'sing-box',
                ok: singboxState == 'active',
              ),
              const SizedBox(width: 6),
              PanelBadge(
                label: 'HY2',
                ok: hysteriaState == 'active',
              ),
              if (updated != null) ...[
                const SizedBox(width: 8),
                Text(
                  updated!,
                  style: const TextStyle(
                    fontSize: 13,
                    color: PanelColors.secondary,
                  ),
                ),
              ],
            ],
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 13,
                color: PanelColors.secondary,
              ),
            ),
          ],
          const SizedBox(height: 12),
          StatRow(
            boxes: [
              StatBox(
                label: '本月合计（$monthLabel）',
                value: formatBytes(monthUsedBytes),
                valueColor: overDisable ? PanelColors.bad : null,
              ),
              StatBox(
                label: '月度额度',
                value: quotaGb != null
                    ? '${quotaGb!.toStringAsFixed(0)} GB'
                    : '不限',
              ),
              StatBox(label: '入站', value: formatBytes(monthRx)),
              StatBox(label: '出站', value: formatBytes(monthTx)),
            ],
          ),
          const SizedBox(height: 12),
          StatRow(
            boxes: [
              StatBox(label: '今日入站', value: formatBytes(todayRx)),
              StatBox(label: '今日出站', value: formatBytes(todayTx)),
              StatBox(
                label: todayLabel.isNotEmpty
                    ? '今日合计（$todayLabel）'
                    : '今日合计',
                value: formatBytes(todayUsedBytes),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (pct != null) ...[
            PanelProgressBar(
              fraction: pct / 100,
              fillColor: barColor,
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '已用 ${pct.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontSize: 12,
                  color: overDisable
                      ? PanelColors.bad
                      : overAlert
                          ? PanelColors.warn
                          : PanelColors.secondary,
                ),
              ),
            ),
          ] else
            const PanelProgressBar(fraction: 0),
          const SizedBox(height: 6),
          Text(
            certDaysLeft >= 0
                ? '节点证书：$certNotAfter（剩 $certDaysLeft 天）'
                : '节点证书：$certNotAfter',
            style: const TextStyle(
              fontSize: 12,
              color: PanelColors.secondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// One user row in the admin user list.
///
/// Styled after the web panel's mobile user table: each row is its
/// own card, grey label on the left, value on the right, status as
/// a `.badge` pill.
class UserTile extends StatelessWidget {
  final PanelUser user;
  final Map<String, String> serverNames;
  final VoidCallback onTap;

  const UserTile({
    super.key,
    required this.user,
    required this.serverNames,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final usage = user.usage;
    final monthUsed = usage != null ? formatBytes(usage.monthTotal) : '—';
    final status = !user.enabled
        ? (user.disabledReason == 'pending_setup' ? '待设置密码' : '已停用')
        : user.isAdmin
            ? '管理员'
            : '正常';
    final statusOk = user.enabled;
    return PanelCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      user.username,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: PanelColors.text,
                      ),
                    ),
                  ),
                  PanelBadge(label: status, ok: statusOk),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: PanelColors.secondary,
                  ),
                ],
              ),
            ),
            PanelRow(label: '本月用量', value: monthUsed),
            if (user.expiresAt != null)
              PanelRow(label: '到期', value: _expiryText(user.expiresAt!)),
          ],
        ),
      ),
    );
  }

  static String _expiryText(int unixSeconds) {
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')}';
  }
}

/// A copyable node-link row (VLESS / HY2 / subscription URL).
///
/// Styled after the web panel's link card: label + copy button on
/// top, the link itself in a `.linkbox` (dark box, light-blue 12px,
/// fully visible and selectable).
class NodeLinkTile extends StatelessWidget {
  final String label;
  final String? link;
  final VoidCallback? onCopy;
  final bool disabled;

  const NodeLinkTile({
    super.key,
    required this.label,
    required this.link,
    this.onCopy,
    this.disabled = false,
  });

  @override
  Widget build(BuildContext context) {
    final text = link ?? '暂无';
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: PanelColors.text,
                  ),
                ),
              ),
              if (disabled)
                const PanelBadge(label: '已停用', ok: false),
              if (link != null) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: onCopy,
                  icon: const Icon(Icons.copy, size: 14),
                  label: const Text('复制'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          LinkBox(text: text),
        ],
      ),
    );
  }
}
