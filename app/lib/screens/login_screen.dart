import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/panel_api.dart';
import '../api/punycode.dart';
import '../storage/session_store.dart';

/// Login screen: panel URL + username + password.
///
/// The panel URL is user-entered and remembered, so one app install
/// works against ANY Mouse Panel deployment (own or someone else's).
/// The password is never stored; only the 30-day session cookie is
/// kept (encrypted) after a successful login.
class LoginScreen extends StatefulWidget {
  final PanelApi Function(String baseUrl) apiFactory;
  final SessionStore store;
  final void Function(PanelApi api, Me me) onLoggedIn;

  const LoginScreen({
    super.key,
    required this.apiFactory,
    required this.store,
    required this.onLoggedIn,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _urlController = TextEditingController();
  final _userController = TextEditingController();
  final _passController = TextEditingController();
  bool _obscurePassword = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.store.panelUrl().then((u) {
      if (u != null && mounted) _urlController.text = u;
    });
    widget.store.lastUsername().then((u) {
      if (u != null && mounted) _userController.text = u;
    });
  }

  @override
  void dispose() {
    _urlController.dispose();
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  /// Normalize what the user typed into a base URL: add https:// when
  /// no scheme is given, strip a trailing slash, and convert a
  /// non-ASCII (e.g. Chinese) hostname to punycode — Dart's Uri.parse
  /// percent-encodes such hosts instead, which makes DNS lookup fail.
  /// The panel is normally served over HTTPS by Caddy; http:// is
  /// allowed for LAN installs.
  String _normalizeUrl(String raw) => normalizePanelUrl(raw);

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final baseUrl = _normalizeUrl(_urlController.text);
    final username = _userController.text.trim();
    final api = widget.apiFactory(baseUrl);
    try {
      final me = await api.login(username, _passController.text);
      await widget.store.savePanelUrl(baseUrl);
      await widget.store.saveLastUsername(username);
      final cookie = api.sessionCookie;
      if (cookie != null) {
        await widget.store.saveSessionCookie(cookie);
      }
      if (!mounted) return;
      widget.onLoggedIn(api, me);
    } on PanelException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = '连接失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('鼠鼠面板')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Login logo: the hamster mascot (transparent PNG).
                Image.asset(
                  'assets/icon/app-icon-1024.png',
                  width: 112,
                  height: 112,
                ),
                const SizedBox(height: 16),
                const Text(
                  '登录你的面板',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '输入面板地址、用户名和密码。面板地址可以是任何部署了鼠鼠面板的服务器。',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _urlController,
                  decoration: const InputDecoration(
                    labelText: '面板地址',
                    hintText: 'panel.example.com:8443',
                    prefixIcon: Icon(Icons.link),
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return '请输入面板地址';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _userController,
                  decoration: const InputDecoration(
                    labelText: '用户名',
                    prefixIcon: Icon(Icons.person),
                    border: OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return '请输入用户名';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _passController,
                  decoration: InputDecoration(
                    labelText: '密码',
                    prefixIcon: const Icon(Icons.lock),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                      onPressed: () => setState(
                        () => _obscurePassword = !_obscurePassword,
                      ),
                    ),
                  ),
                  obscureText: _obscurePassword,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _login(),
                  validator: (v) {
                    if (v == null || v.isEmpty) {
                      return '请输入密码';
                    }
                    return null;
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _busy ? null : _login,
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('登录'),
                ),
                const SizedBox(height: 12),
                const Text(
                  '登录后会话有效期 30 天；密码不会保存在手机上。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
