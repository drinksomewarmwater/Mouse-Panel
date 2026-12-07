import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/panel_api.dart';
import '../api/punycode.dart';
import '../storage/session_store.dart';
import '../widgets/panel_theme.dart';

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

  /// Web `.login-card label`: grey 13px label above each input.
  Widget _fieldLabel(String text) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 13,
              color: PanelColors.secondary,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    // Web login page: no top bar, the card sits 80px down a 380px
    // column (.login-wrap / .login-card).
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 64, 16, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                children: [
                  // Login logo: the hamster mascot (transparent PNG).
                  Image.asset(
                    'assets/icon/app-icon-1024.png',
                    width: 112,
                    height: 112,
                  ),
                  const SizedBox(height: 16),
                  PanelCard(
                    padding: const EdgeInsets.all(24),
                    margin: EdgeInsets.zero,
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            '鼠鼠面板',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: PanelColors.text,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '输入面板地址、用户名和密码。面板地址可以是任何部署了鼠鼠面板的服务器。',
                            style: TextStyle(
                              fontSize: 13,
                              color: PanelColors.secondary,
                            ),
                          ),
                          _fieldLabel('面板地址'),
                          TextFormField(
                            controller: _urlController,
                            decoration: const InputDecoration(
                              hintText: 'panel.example.com:8443',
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
                          _fieldLabel('用户名'),
                          TextFormField(
                            controller: _userController,
                            decoration: const InputDecoration(
                              hintText: '用户名',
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
                          _fieldLabel('密码'),
                          TextFormField(
                            controller: _passController,
                            decoration: InputDecoration(
                              hintText: '密码',
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                  color: PanelColors.secondary,
                                ),
                                onPressed: () => setState(
                                  () =>
                                      _obscurePassword = !_obscurePassword,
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
                            const SizedBox(height: 10),
                            Text(
                              _error!,
                              style: const TextStyle(
                                fontSize: 13,
                                color: PanelColors.bad,
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          FilledButton(
                            onPressed: _busy ? null : _login,
                            child: _busy
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('登录'),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            '登录后会话有效期 30 天；密码不会保存在手机上。',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: PanelColors.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
