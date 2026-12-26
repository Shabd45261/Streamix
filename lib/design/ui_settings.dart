import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'color.dart';
import 'haptics.dart';

/// The style of the floating dock, chosen in Settings → Appearance.
enum DockStyle { pill, labeled, iconsOnly, classic }

extension DockStyleLabel on DockStyle {
  String get label => switch (this) {
        DockStyle.pill => 'Pill',
        DockStyle.labeled => 'Labeled',
        DockStyle.iconsOnly => 'Icons only',
        DockStyle.classic => 'Classic bar',
      };
}

/// UI-only preferences (calm mode, haptics, font scale/family, surface
/// variant). Kept out of AppState on purpose: AppState owns content and
/// profiles, this owns how the interface is drawn.
class UiSettings extends ChangeNotifier {
  bool? _calmOverride; // null = follow the OS reduce-motion flag
  bool _haptics = true;
  double _fontScale = 1;
  String _fontFamily = 'nunito';
  ThemeVariant _themeVariant = ThemeVariant.dark;
  DockStyle _dockStyle = DockStyle.pill;
  bool _autoplay = true;
  bool _theatre = false;
  double _defaultSpeed = 1.0;
  int _seekSeconds = 10;
  bool _askResume = true;
  List<String> _settingsOrder = const [];
  bool _ready = false;

  bool? get calmOverride => _calmOverride;
  bool get haptics => _haptics;
  double get fontScale => _fontScale;
  String get fontFamily => _fontFamily;
  ThemeVariant get themeVariant => _themeVariant;
  DockStyle get dockStyle => _dockStyle;

  /// Global Up-next autoplay, shared by every Watch page.
  bool get autoplay => _autoplay;

  /// Theatre mode: the player takes the full width and the secondary column
  /// drops below. Remembered across pages and launches.
  bool get theatre => _theatre;

  /// Default playback speed for new sessions (player may still remember a
  /// per-title speed).
  double get defaultSpeed => _defaultSpeed;

  /// Double-tap / small seek step in seconds.
  int get seekSeconds => _seekSeconds;

  /// Ask before resuming from a saved position.
  bool get askResume => _askResume;

  /// Bento order on the Settings hub, by category id.
  List<String> get settingsOrder => _settingsOrder;
  bool get ready => _ready;

  /// The effective calm flag: the explicit setting, or the OS reduce-motion.
  bool calm(bool systemReduceMotion) => _calmOverride ?? systemReduceMotion;

  Future<void> init() async {
    if (_ready) return;
    try {
      final sp = await SharedPreferences.getInstance();
      final calm = sp.getString('ui_calm');
      _calmOverride = calm == 'on' ? true : calm == 'off' ? false : null;
      _haptics = sp.getBool('ui_haptics') ?? true;
      _fontScale = (sp.getDouble('ui_font_scale') ?? 1).clamp(.80, 1.35).toDouble();
      _fontFamily = sp.getString('ui_font_family') ?? 'nunito';
      final variant = sp.getString('ui_theme_variant');
      _themeVariant = ThemeVariant.values.firstWhere((v) => v.name == variant, orElse: () => ThemeVariant.dark);
      final dock = sp.getString('ui_dock_style');
      _dockStyle = DockStyle.values.firstWhere((v) => v.name == dock, orElse: () => DockStyle.pill);
      _autoplay = sp.getBool('ui_autoplay') ?? true;
      _theatre = sp.getBool('ui_theatre') ?? false;
      _defaultSpeed = (sp.getDouble('ui_default_speed') ?? 1.0).clamp(0.25, 3.0).toDouble();
      _seekSeconds = (sp.getInt('ui_seek_seconds') ?? 10).clamp(5, 60);
      _askResume = sp.getBool('ui_ask_resume') ?? true;
      _settingsOrder = sp.getStringList('ui_settings_order') ?? const [];
    } catch (_) {}
    Haptics.enabled = _haptics;
    _ready = true;
    notifyListeners();
  }

  Future<void> setCalm(bool? value) async {
    _calmOverride = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('ui_calm', value == null ? 'system' : value ? 'on' : 'off');
    } catch (_) {}
  }

  Future<void> setHaptics(bool value) async {
    _haptics = value;
    Haptics.enabled = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool('ui_haptics', value);
    } catch (_) {}
  }

  Future<void> setFontScale(double value) async {
    _fontScale = value.clamp(.80, 1.35).toDouble();
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setDouble('ui_font_scale', _fontScale);
    } catch (_) {}
  }

  Future<void> setFontFamily(String id) async {
    _fontFamily = id;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('ui_font_family', id);
    } catch (_) {}
  }

  Future<void> setThemeVariant(ThemeVariant variant) async {
    _themeVariant = variant;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('ui_theme_variant', variant.name);
    } catch (_) {}
  }

  Future<void> setDockStyle(DockStyle style) async {
    _dockStyle = style;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString('ui_dock_style', style.name);
    } catch (_) {}
  }

  Future<void> setAutoplay(bool value) async {
    _autoplay = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool('ui_autoplay', value);
    } catch (_) {}
  }

  Future<void> setTheatre(bool value) async {
    _theatre = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool('ui_theatre', value);
    } catch (_) {}
  }

  Future<void> setDefaultSpeed(double value) async {
    _defaultSpeed = value.clamp(0.25, 3.0).toDouble();
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setDouble('ui_default_speed', _defaultSpeed);
    } catch (_) {}
  }

  Future<void> setSeekSeconds(int value) async {
    _seekSeconds = value.clamp(5, 60);
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt('ui_seek_seconds', _seekSeconds);
    } catch (_) {}
  }

  Future<void> setAskResume(bool value) async {
    _askResume = value;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool('ui_ask_resume', value);
    } catch (_) {}
  }

  Future<void> setSettingsOrder(List<String> ids) async {
    _settingsOrder = List.unmodifiable(ids);
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('ui_settings_order', ids);
    } catch (_) {}
  }
}
