import 'package:flutter/material.dart';

import '../api/models.dart';

/// A traffic card for one server: month usage vs quota, today usage,
/// service state and certificate expiry.
class TrafficCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final num monthUsedBytes;
  final double? quotaGb;
  final num todayUsedBytes;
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
    required this.monthUsedBytes,
    required this.quotaGb,
    required this.todayUsedBytes,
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

  /// Build from GET /api/data (local server).
  factory TrafficCard.fromLocal(LocalData d, String title) {
    return TrafficCard(
      title: title,
      subtitle: d.domain,
      monthUsedBytes: d.monthTotal,
      quotaGb: d.quotaGb,
      todayUsedBytes: d.todayTotal,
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
      monthUsedBytes: s.monthTotal,
      quotaGb: s.quotaGb,
      todayUsedBytes: s.todayTotal,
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
    final theme = Theme.of(context);
    final overAlert =
        pct != null && pct >= alertThresholdPct;
    final overDisable =
        pct != null && pct >= disableThresholdPct;
    final barColor = overDisable
        ? Colors.red
        : overAlert
            ? Colors.orange
            : theme.colorScheme.primary;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (updated != null)
                  Text(
                    updated!,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
            if (subtitle.isNotEmpty)
              Text(subtitle, style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('本月 $monthLabel', style: theme.textTheme.bodyMedium),
                Text(
                  quotaGb != null
                      ? '${formatBytes(monthUsedBytes)} / ${quotaGb!.toStringAsFixed(0)} GB'
                      : formatBytes(monthUsedBytes),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: overDisable ? Colors.red : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (pct != null)
              LinearProgressIndicator(
                value: (pct / 100).clamp(0.0, 1.0),
                backgroundColor:
                    theme.colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(barColor),
              )
            else
              LinearProgressIndicator(
                backgroundColor:
                    theme.colorScheme.surfaceContainerHighest,
              ),
            if (pct != null)
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '${pct.toStringAsFixed(1)}%',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  todayLabel.isNotEmpty
                      ? '今日 $todayLabel：${formatBytes(todayUsedBytes)}'
                      : '今日：${formatBytes(todayUsedBytes)}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  'sing-box $singboxState · HY2 $hysteriaState',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              certDaysLeft >= 0
                  ? '节点证书：$certNotAfter（剩 $certDaysLeft 天）'
                  : '节点证书：$certNotAfter',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// A small tile for one user row in the admin user list.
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
    final theme = Theme.of(context);
    final usage = user.usage;
    final monthUsed =
        usage != null ? formatBytes(usage.monthTotal) : '—';
    final status = !user.enabled
        ? (user.disabledReason == 'pending_setup'
            ? '待设置密码'
            : '已停用')
        : user.isAdmin
            ? '管理员'
            : '正常';
    return ListTile(
      title: Text(user.username),
      subtitle: Text(
        '本月 $monthUsed'
        '${user.expiresAt != null ? ' · 到期 ${_expiryText(user.expiresAt!)}' : ''}',
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: user.enabled
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              status,
              style: theme.textTheme.bodySmall,
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: onTap,
    );
  }

  static String _expiryText(int unixSeconds) {
    final dt = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')}';
  }
}

/// A copyable node-link row (VLESS / HY2 / subscription URL).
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
    final theme = Theme.of(context);
    final text = link ?? '暂无';
    return ListTile(
      title: Text(label),
      subtitle: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          fontFamily: 'monospace',
        ),
      ),
      trailing: link == null
          ? null
          : IconButton(
              icon: const Icon(Icons.copy),
              tooltip: '复制',
              onPressed: onCopy,
            ),
      leading: disabled
          ? const Icon(Icons.block, color: Colors.red)
          : null,
    );
  }
}
