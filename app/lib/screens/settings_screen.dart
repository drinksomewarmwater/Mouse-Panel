import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/panel_api.dart';
import '../widgets/panel_theme.dart';

/// Settings / about: panel info, own password + rename (regular
/// users), admin password, panel rename, alerts, logout.
class SettingsScreen extends StatefulWidget {
  final PanelApi api;
  final Me me;
  final String panelUrl;
  final VoidCallback onLoggedOut;
  final VoidCallback onPanelRenamed;

  const SettingsScreen({
    super.key,
    required this.api,
    required this.me,
    required this.panelUrl,
    required this.onLoggedOut,
    required this.onPanelRenamed,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _panelName = '';
  String _subconvertSummary = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.api.config().then((c) {
      if (mounted) {
        setState(() {
          _panelName = c.panelName;
          _subconvertSummary = _subconvertSummaryText(
              c.subconvertBackend, c.subconvertTemplate, c, c.subconvertUseShortLink);
        });
      }
    }).catchError((_) {});
  }

  Future<void> _snack(String msg) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _changeMyPassword() async {
    final cur = TextEditingController();
    final next = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改密码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: cur,
              decoration: const InputDecoration(
                labelText: '当前密码',
              ),
              obscureText: true,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: next,
              decoration: const InputDecoration(
                labelText: '新密码（至少 6 位）',
              ),
              obscureText: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await widget.api.changeMyPassword(cur.text, next.text);
      await _snack('密码已修改');
    } on PanelException catch (e) {
      await _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renameMe() async {
    final controller = TextEditingController(text: widget.me.username);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('改名'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: '新用户名',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || name == widget.me.username) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.renameMe(name);
      await _snack('已改名：$name');
    } on PanelException catch (e) {
      await _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeAdminPassword() async {
    final controller = TextEditingController();
    final pw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改管理员密码'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: '新密码（至少 6 位）',
          ),
          obscureText: true,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (pw == null || pw.isEmpty) return;
    setState(() => _busy = true);
    try {
      await widget.api.setAdminPassword(pw);
      await _snack('管理员密码已修改');
    } on PanelException catch (e) {
      await _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renamePanel() async {
    final controller = TextEditingController(text: _panelName);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('面板名称'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: '名称（1–32 个字符）',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    setState(() => _busy = true);
    try {
      await widget.api.setPanelName(name);
      if (mounted) setState(() => _panelName = name);
      widget.onPanelRenamed();
      await _snack('面板名称已修改');
    } on PanelException catch (e) {
      await _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _subconvertSummaryText(
      String backend, String template, PanelConfig cfg, bool useShortLink) {
    if (backend.isEmpty) {
      return useShortLink ? '短链（面板原生订阅）' : '未设置（保持现状）';
    }
    var label = '不指定（用后端默认规则）';
    if (template == 'custom') {
      label = '自定义';
    } else if (template.isNotEmpty) {
      final found =
          cfg.subconvertTemplates.where((t) => t.key == template).toList();
      if (found.isNotEmpty) label = '${found.first.label} ${found.first.key}';
    }
    return '$backend · $label${useShortLink ? ' · 短链' : ''}';
  }

  Future<void> _editSubconvert() async {
    PanelConfig cfg;
    try {
      cfg = await widget.api.config();
    } on PanelException catch (e) {
      await _snack(e.message);
      return;
    }
    if (!mounted) return;
    final backend = TextEditingController(text: cfg.subconvertBackend);
    final customUrl = TextEditingController(text: cfg.subconvertCustomUrl);
    var template = cfg.subconvertTemplate;
    var useShortLink = cfg.subconvertUseShortLink;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('订阅转换设置'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: backend,
                  decoration: const InputDecoration(
                    labelText: '转换后端（留空 = 不转换）',
                    hintText: '比如 https://sub.example.com',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: template,
                  decoration:
                      const InputDecoration(labelText: '配置文件模板'),
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('不指定（用后端默认规则）'),
                    ),
                    ...cfg.subconvertTemplates.map(
                      (t) => DropdownMenuItem(
                        value: t.key,
                        child: Text(
                          '${t.label} ${t.key}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const DropdownMenuItem(
                      value: 'custom',
                      child: Text('自定义'),
                    ),
                  ],
                  onChanged: (v) {
                    setDlg(() {
                      template = v ?? '';
                    });
                  },
                ),
                if (template == 'custom') ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: customUrl,
                    decoration: const InputDecoration(
                      labelText: '自定义配置文件链接',
                      hintText: 'https://…/*.ini',
                    ),
                  ),
                ],
                CheckboxListTile(
                  title: const Text('是否使用短链'),
                  subtitle: const Text('勾选后订阅链接换成短链，完整链接不再显示'),
                  value: useShortLink,
                  onChanged: (v) {
                    setDlg(() {
                      useShortLink = v ?? false;
                    });
                  },
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                const SizedBox(height: 12),
                const Text(
                  '只改复制出来的订阅链接：后端地址 + 原订阅地址 + 配置文件拼成转换链接，Clash 导入后按模板分组；后端留空就是现状。转换后端须能直接访问面板地址；转换后 Clash 里剩余流量的显示可能丢失，须实测。注意：转换链接固定为 Clash 格式，其他客户端导入同一链接会拿到 Clash 配置。勾选「是否使用短链」后，复制出来的订阅链接换成短链（面板域名 /s/短码，打开会跳转到完整订阅链接），完整链接不再显示；不勾选则正常输出完整链接。',
                  style: TextStyle(
                    fontSize: 12,
                    color: PanelColors.secondary,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final b = backend.text.trim();
    final c = customUrl.text.trim();
    if (b.isNotEmpty &&
        !(b.startsWith('http://') || b.startsWith('https://'))) {
      await _snack('转换后端须为 http(s) 地址');
      return;
    }
    if (template == 'custom' &&
        c.isNotEmpty &&
        !(c.startsWith('http://') || c.startsWith('https://'))) {
      await _snack('自定义配置文件链接须为 http(s) 地址');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.setSubconvert(
          backend: b, template: template, customUrl: c, useShortLink: useShortLink);
      if (mounted) {
        setState(() => _subconvertSummary =
            _subconvertSummaryText(b, template, cfg, useShortLink));
      }
      await _snack('订阅转换设置已保存');
    } on PanelException catch (e) {
      await _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('将清除本机的会话，退出后需要重新登录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.api.logout();
    widget.onLoggedOut();
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          PanelCard(
            child: Column(
              children: [
                PanelRow(label: '面板地址', value: widget.panelUrl),
                PanelRow(
                  label: '当前账号',
                  value:
                      '${me.username}（${me.isAdmin ? '管理员' : '普通用户'}）',
                ),
                if (_panelName.isNotEmpty)
                  PanelRow(
                    label: '面板名称',
                    valueWidget: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _panelName,
                          style: const TextStyle(
                            fontSize: 14,
                            color: PanelColors.text,
                          ),
                        ),
                        if (me.isAdmin) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: _busy ? null : _renamePanel,
                            child: const Text('修改'),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (!me.isAdmin &&
              (me.allowPwChange || me.allowNameChange))
            PanelCard(
              child: Column(
                children: [
                  if (me.allowPwChange) ...[
                    PanelActionButton(
                      icon: Icons.lock,
                      label: '修改密码',
                      onTap: _busy ? null : _changeMyPassword,
                    ),
                  ],
                  if (me.allowPwChange && me.allowNameChange)
                    const SizedBox(height: 8),
                  if (me.allowNameChange)
                    PanelActionButton(
                      icon: Icons.edit,
                      label: '改名',
                      onTap: _busy ? null : _renameMe,
                    ),
                ],
              ),
            ),
          if (me.isAdmin)
            PanelCard(
              child: PanelActionButton(
                icon: Icons.lock,
                label: '修改管理员密码',
                onTap: _busy ? null : _changeAdminPassword,
              ),
            ),
          if (me.isAdmin)
            PanelCard(
              child: PanelActionButton(
                icon: Icons.swap_horiz,
                label: '订阅转换设置',
                subtitle:
                    _subconvertSummary.isEmpty ? null : _subconvertSummary,
                onTap: _busy ? null : _editSubconvert,
              ),
            ),
          const PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '关于',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: PanelColors.text,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  '鼠鼠面板 App V1.2.3\n'
                  '配合鼠鼠面板使用，登录任意部署了鼠鼠面板的服务器。',
                  style: TextStyle(
                    fontSize: 13,
                    color: PanelColors.secondary,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: PanelActionButton(
              icon: Icons.logout,
              label: '退出登录',
              danger: true,
              onTap: _busy ? null : _logout,
            ),
          ),
        ],
      ),
    );
  }
}
