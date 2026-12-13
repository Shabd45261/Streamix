import 'dart:async';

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
  bool _expired = false;

  String? get cookie => _cookie;
  String? get accountName => _name;
  bool get signedIn => (_cookie ?? '').isNotEmpty;
  bool get ready => _ready;

  /// True when youtube.com rejected the stored cookie (expired or revoked).
  /// The session is kept until the user signs in again, so queued work does
  /// not flip between signed-in and anonymous on one bad response.
  bool get sessionExpired => _expired;

  Future<void> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _cookie = sp.getString(_cookieKey);
      _name = sp.getString(_nameKey);
    } catch (_) {
      _cookie = null;
    }
    _expired = false;
    _ready = true;
    YoutubeService.configureAuth(_cookie);
    notifyListeners();
    if (signedIn) unawaited(checkSession());
  }

  /// Re-validates the stored cookie against youtube.com. A network failure
  /// leaves the session as it is; only a definite signed-out answer marks it
  /// expired. Returns true when the session is still usable.
  Future<bool> checkSession() async {
    final cookie = _cookie;
    if (cookie == null || cookie.isEmpty) return false;
    final status = await YoutubeService.probeSession();
    // The user signed in or out while the probe was in flight.
    if (_cookie != cookie) return !_expired;
    if (status.reachable && !status.signedIn) {
      if (!_expired) {
        _expired = true;
        notifyListeners();
      }
      return false;
    }
    if (!status.signedIn) return !_expired;
    var changed = false;
    if (_expired) {
      _expired = false;
      changed = true;
    }
    final name = status.name;
    if (name != null && name.isNotEmpty && name != _name) {
      _name = name;
      changed = true;
      try {
        final sp = await SharedPreferences.getInstance();
        await sp.setString(_nameKey, name);
      } catch (_) {}
    }
    if (changed) notifyListeners();
    return true;
  }

  /// Marks the session expired without probing (e.g. the account feed came
  /// back empty on a signed-in request).
  void markExpired() {
    if (_expired) return;
    _expired = true;
    notifyListeners();
  }

  Future<void> signIn(String cookie, {String? name}) async {
    _cookie = cookie;
    _name = name;
    _expired = false;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_cookieKey, cookie);
      if (name != null) await sp.setString(_nameKey, name);
    } catch (_) {}
    YoutubeService.configureAuth(cookie);
    notifyListeners();
    unawaited(checkSession());
  }

  Future<void> signOut() async {
    _cookie = null;
    _name = null;
    _expired = false;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.remove(_cookieKey);
      await sp.remove(_nameKey);
      // The cached home feed was built from this account; do not show it to
      // the anonymous feed or the next account.
      await sp.remove('yt_home_cache');
    } catch (_) {}
    YoutubeService.configureAuth(null);
    notifyListeners();
  }
}
