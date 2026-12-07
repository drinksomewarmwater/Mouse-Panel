import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../api/panel_api.dart';
import '../widgets/panel_theme.dart';
import '../widgets/traffic_card.dart';

/// Admin node links: local + remote VLESS/HY2 links, with one-tap
/// copy and credential rotation (local + each remote server).
class NodesScreen extends StatefulWidget {
  final PanelApi api;

  const NodesScreen({super.key, required this.api});

  @override
  State<NodesScreen> createState() => _NodesScreenState();
}

class _NodesScreenState extends State<NodesScreen> {
  bool _loading = true;
  String? _error;
  List<ServerEntry> _servers = [];
  NodeLinks? _localLinks;
  final Map<String, NodeLinks> _remoteLinks = {};
  bool _busy = false;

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
      final servers = await widget.api.servers();
      final local = await widget.api.localLinks();
      final remote = <String, NodeLinks>{};
      for (final s in servers) {
        if (s.isLocal) continue;
        try {
          remote[s.id] = await widget.api.remoteLinks(s.id);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _servers = servers;
        _localLinks = local;
        _remoteLinks.clear();
        _remoteLinks.addAll(remote);
      });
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

  Future<void> _rotate(String serverId, String node) async {
    final serverName = serverId == 'local'
        ? '本机'
        : _servers
                .where((s) => s.id == serverId)
                .firstOrNull
                ?.name ??
            serverId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('轮换凭证'),
        content: Text(
          '将轮换 $serverName 的 $node 凭证，旧链接立即失效。确定吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('轮换'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final res = serverId == 'local'
          ? await widget.api.rotateLocal(node)
          : await widget.api.rotateRemote(serverId, node);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已轮换：${res['link'] ?? ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
      _refresh();
    } on PanelException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('节点链接'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: _refresh,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        color: PanelColors.bad,
                      ),
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    children: [
                      if (_localLinks != null)
                        _serverSection(
                          'local',
                          _localName(),
                          _localLinks!,
                        ),
                      for (final s in _servers)
                        if (!s.isLocal && _remoteLinks[s.id] != null)
                          _serverSection(
                            s.id,
                            s.name,
                            _remoteLinks[s.id]!,
                          ),
                    ],
                  ),
                ),
    );
  }

  String _localName() {
    for (final s in _servers) {
      if (s.isLocal) return s.name;
    }
    return '本机';
  }

  Widget _serverSection(String id, String name, NodeLinks links) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: PanelSectionTitle(
            title: name,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : () => _rotate(id, 'vless'),
                  child: const Text('轮换 VLESS'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _busy ? null : () => _rotate(id, 'hy2'),
                  child: const Text('轮换 HY2'),
                ),
              ],
            ),
          ),
        ),
        NodeLinkTile(
          label: 'VLESS',
          link: links.vless,
          onCopy: () => _copy('VLESS 链接', links.vless),
        ),
        NodeLinkTile(
          label: 'HY2',
          link: links.hy2,
          onCopy: () => _copy('HY2 链接', links.hy2),
        ),
      ],
    );
  }
}
