import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'youtube.dart';

/// The signed-in YouTube session. The cookie header is taken over from the
/// in-app sign-in browser (Google's own page does the actual login; the app
/// never sees the password) and kept in the app's private preferences.
class YoutubeAuth extends ChangeNotifier {
  YoutubeAuth._();
  static final YoutubeAuth instance = YoutubeAuth._();

  static const _cookieKey = 'youtube_cookie';
  static const _nameKey = 'youtube_account_name';

  String? _cookie;
  String? _name;
  bool _ready = false;

  String? get cookie => _cookie;
  String? get accountName => _name;
  bool get signedIn => (_cookie ?? '').isNotEmpty;
  bool get ready => _ready;

  Future<void> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _cookie = sp.getString(_cookieKey);
      _name = sp.getString(_nameKey);
    } catch (_) {
      _cookie = null;
    }
    _ready = true;
    YoutubeService.configureAuth(_cookie);
    notifyListeners();
  }

  Future<void> signIn(String cookie, {String? name}) async {
    _cookie = cookie;
    _name = name;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_cookieKey, cookie);
      if (name != null) await sp.setString(_nameKey, name);
    } catch (_) {}
    YoutubeService.configureAuth(cookie);
    notifyListeners();
  }

  Future<void> signOut() async {
    _cookie = null;
    _name = null;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.remove(_cookieKey);
      await sp.remove(_nameKey);
    } catch (_) {}
    YoutubeService.configureAuth(null);
    notifyListeners();
  }
}
