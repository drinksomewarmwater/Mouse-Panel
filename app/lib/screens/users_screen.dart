import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/panel_api.dart';
import '../widgets/panel_theme.dart';
import '../widgets/traffic_card.dart';

/// Admin user management: list all users with monthly usage,
/// add a user (returns a one-time setup token), open a user to edit.
class UsersScreen extends StatefulWidget {
  final PanelApi api;
  final void Function(PanelUser user, Map<String, String> serverNames)
      onOpenUser;

  const UsersScreen({
    super.key,
    required this.api,
    required this.onOpenUser,
  });

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  bool _loading = true;
  String? _error;
  List<PanelUser> _users = [];
  Map<String, String> _serverNames = {};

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
      final users = await widget.api.users();
      if (!mounted) return;
      setState(() {
        _serverNames = {
          for (final s in servers) s.id: s.name,
        };
        _users = users;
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

  Future<void> _addUser() async {
    final nameController = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加用户'),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(
            hintText: '只允许字母、数字、下划线等',
          ),
          autofocus: true,
          autocorrect: false,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(nameController.text.trim()),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty) return;
    try {
      final token = await widget.api.createUser(result);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('一次性口令'),
          content: SelectableText(
            '请把这个口令交给新用户（只显示一次）：\n\n$token',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      _refresh();
    } on PanelException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('用户管理'),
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
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _users.length,
                    itemBuilder: (context, i) {
                      final user = _users[i];
                      return UserTile(
                        user: user,
                        serverNames: _serverNames,
                        onTap: () =>
                            widget.onOpenUser(user, _serverNames),
                      );
                    },
                  ),
                ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addUser,
        tooltip: '添加用户',
        child: const Icon(Icons.person_add),
      ),
    );
  }
}
