import 'package:flutter/widgets.dart';

import '../app_state.dart';
import 'profile_spec.dart';
import 'specs.dart';

export 'profile_spec.dart';

/// Listens to [AppState] but only notifies when the active profile actually
/// changes, so the whole app does not rebuild on every progress tick.
class ProfileController extends ChangeNotifier {
  final AppState _app;
  late ProfileType _type;

  ProfileController(this._app) : _type = _app.profile {
    _app.addListener(_sync);
  }

  ProfileType get type => _type;
  ProfileSpec get spec => ProfileSpecs.forType(_type);

  void _sync() {
    if (_app.profile == _type) return;
    _type = _app.profile;
    notifyListeners();
  }

  @override
  void dispose() {
    _app.removeListener(_sync);
    super.dispose();
  }
}

/// Exposes the active [ProfileSpec] to every screen. Mounted above the
/// Navigator so pushed routes see it too.
class ProfileScope extends InheritedNotifier<ProfileController> {
  const ProfileScope({super.key, required ProfileController controller, required super.child})
      : super(notifier: controller);

  static ProfileSpec of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProfileScope>()?.notifier?.spec ?? ProfileSpecs.movies;

  /// Reads the spec without registering a dependency — safe from `initState`,
  /// listeners and other code that runs outside `build`.
  static ProfileSpec specOf(BuildContext context) {
    final element = context.getElementForInheritedWidgetOfExactType<ProfileScope>();
    return (element?.widget as ProfileScope?)?.notifier?.spec ?? ProfileSpecs.movies;
  }

  static ProfileController controllerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProfileScope>()!.notifier!;
}
