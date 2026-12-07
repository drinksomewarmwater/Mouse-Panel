import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../api/panel_api.dart';
import '../widgets/panel_theme.dart';

/// Edit one user (admin): usage, limits, expiry, enable/disable,
/// password, rename, rotate credentials, subscription link, delete.
class UserDetailScreen extends StatefulWidget {
  final PanelApi api;
  final PanelUser user;
  final Map<String, String> serverNames;
  final VoidCallback onChanged;

  const UserDetailScreen({
    super.key,
    required this.api,
    required this.user,
    required this.serverNames,
    required this.onChanged,
  });

  @override
  State<UserDetailScreen> createState() => _UserDetailScreenState();
}

class _UserDetailScreenState extends State<UserDetailScreen> {
  bool _busy = false;

  PanelUser get _user => widget.user;

  Future<void> _run(
    Future<void> Function() task, {
    String? success,
  }) async {
    setState(() => _busy = true);
    try {
      await task();
      widget.onChanged();
      if (!mounted) return;
      if (success != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(success)),
        );
      }
      setState(() {});
    } on PanelException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(String label, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label 已复制')),
    );
  }

  Future<void> _toggleEnabled() async {
    final enable = !_user.enabled;
    await _run(
      () async {
        final cleared =
            await widget.api.setUserEnabled(_user.username, enable);
        if (cleared && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('已启用，到期时间已清除')),
          );
        }
      },
      success: enable ? '已启用' : '已停用',
    );
  }

  Future<void> _rotate() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('轮换凭证'),
        content: const Text(
          '将生成新的 HY2 密码、VLESS UUID 与订阅链接，旧链接立即失效，登录密码不变。确定吗？',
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
    await _run(
      () => widget.api.rotateUser(_user.username),
      success: '已轮换凭证',
    );
  }

  Future<void> _setPassword() async {
    final controller = TextEditingController();
    final pw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('设置密码'),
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
    await _run(
      () => widget.api.setUserPassword(_user.username, pw),
      success: '密码已修改',
    );
  }

  Future<void> _setLimit(String serverId) async {
    final current = _user.limits[serverId];
    final controller = TextEditingController(
      text: current == null ? '' : current.toStringAsFixed(0),
    );
    final input = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('月流量上限（${_serverName(serverId)}）'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'GB，留空表示不限',
          ),
          keyboardType: TextInputType.number,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (input == null) return;
    final value = input.isEmpty ? null : double.tryParse(input);
    if (input.isNotEmpty && value == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入数字')),
      );
      return;
    }
    await _run(
      () => widget.api.setUserLimits(_user.username, {serverId: value}),
      success: '上限已保存',
    );
  }

  Future<void> _setExpiry() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _user.expiresAt != null
          ? DateTime.fromMillisecondsSinceEpoch(_user.expiresAt! * 1000)
          : now.add(const Duration(days: 30)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 3650)),
      helpText: '选择到期日期',
    );
    if (picked == null) return;
    final unix = picked.millisecondsSinceEpoch ~/ 1000;
    await _run(
      () => widget.api.setUserExpiry(_user.username, unix),
      success: '到期时间已保存',
    );
  }

  Future<void> _clearExpiry() async {
    await _run(
      () => widget.api.setUserExpiry(_user.username, null),
      success: '到期时间已清除（永久）',
    );
  }

  Future<void> _rename() async {
    final controller = TextEditingController(text: _user.username);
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
    if (name == null || name.isEmpty || name == _user.username) return;
    await _run(
      () => widget.api.renameUser(_user.username, name),
      success: '已改名',
    );
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除用户'),
        content: Text('确定删除 ${_user.username} 吗？用量记录也会一并删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: PanelColors.dangerBg,
              foregroundColor: PanelColors.dangerText,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(
      () => widget.api.deleteUser(_user.username),
      success: '已删除',
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _showSubUrl() async {
    try {
      final url = await widget.api.userSubUrl(_user.username);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('订阅链接'),
          content: SelectableText(url),
          actions: [
            TextButton(
              onPressed: () => _copy('订阅链接', url),
              child: const Text('复制'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    } on PanelException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  String _serverName(String id) =>
      widget.serverNames[id] ?? id;

  String _expiryText() {
    final exp = _user.expiresAt;
    if (exp == null) return '永久';
    final dt = DateTime.fromMillisecondsSinceEpoch(exp * 1000);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final usage = _user.usage;
    return Scaffold(
      appBar: AppBar(title: Text(_user.username)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          PanelCard(
            child: Column(
              children: [
                PanelRow(
                  label: '状态',
                  valueWidget: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _user.enabled
                            ? '正常'
                            : '已停用（${_user.disabledReason ?? ''}）',
                        style: const TextStyle(
                          fontSize: 14,
                          color: PanelColors.text,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Switch(
                        value: _user.enabled,
                        onChanged: _user.isAdmin || _busy
                            ? null
                            : (_) => _toggleEnabled(),
                      ),
                    ],
                  ),
                ),
                if (usage != null) ...[
                  PanelRow(
                    label: '本月用量',
                    value:
                        '${formatBytes(usage.monthTotal)}（${usage.month}）',
                  ),
                  PanelRow(
                    label: '今日用量',
                    value:
                        '${formatBytes(usage.todayTotal)}（${usage.today}）',
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      const Text(
                        '到期时间',
                        style: TextStyle(
                          fontSize: 13,
                          color: PanelColors.secondary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            _expiryText(),
                            style: const TextStyle(
                              fontSize: 14,
                              color: PanelColors.text,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _busy ? null : _clearExpiry,
                        child: const Text('永久'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _busy ? null : _setExpiry,
                        child: const Text('设置'),
                      ),
                    ],
                  ),
                ),
                ..._user.limits.entries.map(
                  (e) => PanelRow(
                    label: '月上限（${_serverName(e.key)}）',
                    valueWidget: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          e.value == null
                              ? '不限'
                              : '${e.value!.toStringAsFixed(0)} GB',
                          style: const TextStyle(
                            fontSize: 14,
                            color: PanelColors.text,
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed:
                              _busy ? null : () => _setLimit(e.key),
                          child: const Text('修改'),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_user.vlessPort != null)
                  PanelRow(
                    label: 'VLESS 端口',
                    value: '${_user.vlessPort}',
                  ),
              ],
            ),
          ),
          PanelCard(
            child: Column(
              children: [
                PanelActionButton(
                  icon: Icons.link,
                  label: '订阅链接',
                  onTap: _busy ? null : _showSubUrl,
                ),
                const SizedBox(height: 8),
                PanelActionButton(
                  icon: Icons.refresh,
                  label: '轮换凭证',
                  subtitle: '新的 HY2 密码、VLESS UUID 与订阅链接',
                  onTap: _user.isAdmin || _busy ? null : _rotate,
                ),
                const SizedBox(height: 8),
                PanelActionButton(
                  icon: Icons.lock,
                  label: '设置密码',
                  onTap: _user.isAdmin || _busy ? null : _setPassword,
                ),
                const SizedBox(height: 8),
                PanelActionButton(
                  icon: Icons.edit,
                  label: '改名',
                  onTap: _busy ? null : _rename,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: PanelDangerButton(
              label: '删除用户',
              onPressed: _user.isAdmin || _busy ? null : _delete,
            ),
          ),
        ],
      ),
    );
  }
}
