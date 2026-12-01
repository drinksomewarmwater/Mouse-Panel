import 'package:flutter/material.dart';

import 'api/models.dart';
import 'api/panel_api.dart';
import 'screens/dashboard_screen.dart';
import 'screens/login_screen.dart';
import 'screens/nodes_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/user_detail_screen.dart';
import 'screens/users_screen.dart';
import 'storage/session_store.dart';
import 'widgets/slats_background.dart';

void main() {
  runApp(const MousePanelApp());
}

class MousePanelApp extends StatelessWidget {
  const MousePanelApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '鼠鼠面板',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.teal,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        // Transparent so the animated slats background shows through
        // every screen (login + all management pages).
        scaffoldBackgroundColor: Colors.transparent,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
      ),
      // The app matches the web panel: dark, with the animated
      // MicroSlats background behind every page.
      themeMode: ThemeMode.dark,
      // SlatsBackground wraps the whole navigator, so the login page,
      // the dashboard and every pushed route share one continuous
      // animated background.
      builder: (context, child) =>
          SlatsBackground(child: child ?? const SizedBox.shrink()),
      home: const RootScreen(),
    );
  }
}

/// Root: restores the saved session (panel URL + cookie) and shows
/// the dashboard when it is still valid, otherwise the login screen.
class RootScreen extends StatefulWidget {
  const RootScreen({super.key});

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  final _store = SessionStore();
  PanelApi? _api;
  Me? _me;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final url = await _store.panelUrl();
    final cookie = await _store.sessionCookie();
    if (url == null || cookie == null) {
      if (mounted) setState(() => _checking = false);
      return;
    }
    final api = PanelApi(url);
    api.restoreCookie(cookie);
    try {
      final me = await api.tryMe();
      if (me != null && mounted) {
        setState(() {
          _api = api;
          _me = me;
          _checking = false;
        });
        return;
      }
    } catch (_) {
      // Saved session is dead (server restarted / cookie expired):
      // fall through to the login screen.
    }
    api.dispose();
    if (mounted) setState(() => _checking = false);
  }

  void _onLoggedIn(PanelApi api, Me me) {
    setState(() {
      _api = api;
      _me = me;
    });
  }

  Future<void> _onLoggedOut() async {
    final api = _api;
    await _store.clearSessionCookie();
    api?.dispose();
    if (mounted) {
      setState(() {
        _api = null;
        _me = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final api = _api;
    final me = _me;
    if (api == null || me == null) {
      return LoginScreen(
        apiFactory: (baseUrl) => PanelApi(baseUrl),
        store: _store,
        onLoggedIn: _onLoggedIn,
      );
    }
    return HomeScreen(
      api: api,
      me: me,
      onLoggedOut: _onLoggedOut,
    );
  }
}

/// Home: dashboard + user management + nodes + settings.
/// Navigation is a simple stack (push) so the back button works
/// naturally on both Android and iOS.
class HomeScreen extends StatefulWidget {
  final PanelApi api;
  final Me me;
  final VoidCallback onLoggedOut;

  const HomeScreen({
    super.key,
    required this.api,
    required this.me,
    required this.onLoggedOut,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _usersRefreshTick = 0;

  void _openUsers() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UsersScreen(
          key: ValueKey(_usersRefreshTick),
          api: widget.api,
          onOpenUser: _openUserDetail,
        ),
      ),
    );
  }

  void _openUserDetail(
    PanelUser user,
    Map<String, String> serverNames,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserDetailScreen(
          api: widget.api,
          user: user,
          serverNames: serverNames,
          onChanged: () {
            setState(() => _usersRefreshTick++);
          },
        ),
      ),
    );
  }

  void _openNodes() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NodesScreen(api: widget.api),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          api: widget.api,
          me: widget.me,
          panelUrl: widget.api.origin,
          onLoggedOut: widget.onLoggedOut,
          onPanelRenamed: () => setState(() {}),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DashboardScreen(
      api: widget.api,
      me: widget.me,
      onOpenUsers: _openUsers,
      onOpenNodes: _openNodes,
      onOpenSettings: _openSettings,
    );
  }
}
