import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../api/panel_api.dart';
import '../widgets/panel_theme.dart';
import '../widgets/traffic_card.dart';

/// Dashboard: server traffic cards + node links.
///
/// Admins see every server's traffic (local /api/data plus each
/// remote /api/remote/{id}/status) and the admin node links.
/// Regular users see their own usage (/api/user/usage), their own
/// per-server links (/api/user/links) and their subscription URL.
class DashboardScreen extends StatefulWidget {
  final PanelApi api;
  final Me me;
  final VoidCallback onOpenUsers;
  final VoidCallback onOpenNodes;
  final VoidCallback onOpenSettings;

  const DashboardScreen({
    super.key,
    required this.api,
    required this.me,
    required this.onOpenUsers,
    required this.onOpenNodes,
    required this.onOpenSettings,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _loading = true;
  String? _error;
  LocalData? _local;
  List<ServerEntry> _servers = [];
  final Map<String, RemoteStatus> _remoteStatus = {};
  final Map<String, NodeLinks> _remoteLinks = {};
  NodeLinks? _localLinks;
  UserUsage? _myUsage;
  List<UserServerLink> _myLinks = [];
  String? _mySubUrl;
  String _panelName = '鼠鼠面板';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final panelName = await widget.api.config().then(
            (c) => c.panelName,
            onError: (_) => '鼠鼠面板',
          );
      if (widget.me.isAdmin) {
        final local = await widget.api.localData();
        final servers = await widget.api.servers();
        final links = await widget.api.localLinks();
        final remoteStatus = <String, RemoteStatus>{};
        final remoteLinks = <String, NodeLinks>{};
        for (final s in servers) {
          if (s.isLocal) continue;
          try {
            remoteStatus[s.id] = await widget.api.remoteStatus(s.id);
          } catch (_) {
            // A remote that does not answer keeps its card hidden;
            // the admin can check it from the server settings.
          }
          try {
            remoteLinks[s.id] = await widget.api.remoteLinks(s.id);
          } catch (_) {}
        }
        if (!mounted) return;
        setState(() {
          _panelName = panelName;
          _local = local;
          _servers = servers;
          _remoteStatus.clear();
          _remoteStatus.addAll(remoteStatus);
          _remoteLinks.clear();
          _remoteLinks.addAll(remoteLinks);
          _localLinks = links;
        });
      } else {
        final usage = await widget.api.myUsage();
        final links = await widget.api.myLinks();
        final sub = await widget.api.mySubUrl();
        if (!mounted) return;
        setState(() {
          _panelName = panelName;
          _myUsage = usage;
          _myLinks = links;
          _mySubUrl = sub;
        });
      }
    } on PanelException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '加载失败：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _copy(String label, String? text) async {
    if (text == null || text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label 已复制')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                _panelName,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_local?.updated != null) ...[
              const SizedBox(width: 8),
              Text(
                _local!.updated!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                  color: PanelColors.secondary,
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: _refresh,
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: '设置',
            onPressed: widget.onOpenSettings,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            color: PanelColors.bad,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _refresh,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _refresh,
                  child: widget.me.isAdmin ? _adminBody() : _userBody(),
                ),
      floatingActionButton: widget.me.isAdmin
          ? FloatingActionButton(
              onPressed: widget.onOpenUsers,
              tooltip: '用户管理',
              child: const Icon(Icons.group),
            )
          : null,
    );
  }

  Widget _adminBody() {
    final children = <Widget>[];
    if (_local != null) {
      children.add(
        TrafficCard.fromLocal(_local!, _serverDisplayName('local')),
      );
    }
    for (final s in _servers) {
      if (s.isLocal) continue;
      final st = _remoteStatus[s.id];
      if (st == null) continue;
      children.add(TrafficCard.fromRemote(st, s.name));
    }
    children.add(
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: PanelSectionTitle(
          title: '节点链接',
          trailing: TextButton(
            onPressed: widget.onOpenNodes,
            child: const Text('全部'),
          ),
        ),
      ),
    );
    if (_localLinks != null) {
      children.add(
        NodeLinkTile(
          label: '${_serverDisplayName('local')} VLESS',
          link: _localLinks!.vless,
          onCopy: () => _copy('VLESS 链接', _localLinks!.vless),
        ),
      );
      children.add(
        NodeLinkTile(
          label: '${_serverDisplayName('local')} HY2',
          link: _localLinks!.hy2,
          onCopy: () => _copy('HY2 链接', _localLinks!.hy2),
        ),
      );
    }
    for (final s in _servers) {
      if (s.isLocal) continue;
      final links = _remoteLinks[s.id];
      if (links == null) continue;
      children.add(
        NodeLinkTile(
          label: '${s.name} VLESS',
          link: links.vless,
          onCopy: () => _copy('VLESS 链接', links.vless),
        ),
      );
      children.add(
        NodeLinkTile(
          label: '${s.name} HY2',
          link: links.hy2,
          onCopy: () => _copy('HY2 链接', links.hy2),
        ),
      );
    }
    return ListView(children: children);
  }

  Widget _userBody() {
    final usage = _myUsage;
    final children = <Widget>[];
    if (usage != null) {
      children.add(
        PanelCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '我的流量',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: PanelColors.text,
                      ),
                    ),
                  ),
                  PanelBadge(
                    label: widget.me.enabled ? '正常' : '已停用',
                    ok: widget.me.enabled,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              StatRow(
                boxes: [
                  StatBox(
                    label: '本月（${usage.month}）',
                    value: formatBytes(usage.monthTotal),
                  ),
                  StatBox(
                    label: '今日（${usage.today}）',
                    value: formatBytes(usage.todayTotal),
                  ),
                ],
              ),
              if (widget.me.enabled == false) ...[
                const SizedBox(height: 10),
                Text(
                  '账号已停用：${widget.me.disabledReason ?? ''}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: PanelColors.bad,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }
    children.add(
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: PanelSectionTitle(title: '我的节点'),
      ),
    );
    for (final l in _myLinks) {
      children.add(
        NodeLinkTile(
          label: '${l.name} HY2',
          link: l.link,
          disabled: l.disabled ?? false,
          onCopy: () => _copy('HY2 链接', l.link),
        ),
      );
      children.add(
        NodeLinkTile(
          label: '${l.name} VLESS',
          link: l.vlessLink,
          disabled: l.disabled ?? false,
          onCopy: () => _copy('VLESS 链接', l.vlessLink),
        ),
      );
    }
    if (_mySubUrl != null && _mySubUrl!.isNotEmpty) {
      children.add(
        NodeLinkTile(
          label: '订阅链接',
          link: _mySubUrl,
          onCopy: () => _copy('订阅链接', _mySubUrl),
        ),
      );
    }
    return ListView(children: children);
  }

  String _serverDisplayName(String id) {
    if (id == 'local') {
      for (final s in _servers) {
        if (s.isLocal) return s.name;
      }
      return '本机';
    }
    for (final s in _servers) {
      if (s.id == id) return s.name;
    }
    return id;
  }
}
