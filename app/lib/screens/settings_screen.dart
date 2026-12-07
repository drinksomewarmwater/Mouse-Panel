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
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.api.config().then((c) {
      if (mounted) setState(() => _panelName = c.panelName);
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
                  '鼠鼠面板 App V1.2.2\n'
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
