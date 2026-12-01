import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists the login state on device.
///
/// - The panel base URL and last username are plain preferences
///   (not secrets) — the URL is needed to build every request.
/// - The session cookie (`panel_session`, 30 days) is stored
///   encrypted via flutter_secure_storage.
/// - The password is NEVER stored.
class SessionStore {
  static const _kPanelUrl = 'panel_url';
  static const _kLastUsername = 'last_username';
  static const _kSessionCookie = 'panel_session_cookie';

  static const _secure = FlutterSecureStorage();

  /// Saved panel base URL (e.g. https://panel.example.com:8443).
  Future<String?> panelUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kPanelUrl);
  }

  Future<void> savePanelUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPanelUrl, url);
  }

  Future<String?> lastUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kLastUsername);
  }

  Future<void> saveLastUsername(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLastUsername, username);
  }

  Future<String?> sessionCookie() async {
    return _secure.read(key: _kSessionCookie);
  }

  Future<void> saveSessionCookie(String cookie) async {
    await _secure.write(key: _kSessionCookie, value: cookie);
  }

  Future<void> clearSessionCookie() async {
    await _secure.delete(key: _kSessionCookie);
  }

  /// Clear everything (full logout / switch panel).
  Future<void> clearAll() async {
    await clearSessionCookie();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kPanelUrl);
    await prefs.remove(_kLastUsername);
  }
}
