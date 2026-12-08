import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../app_state.dart';
import '../theme.dart';

class ProfileSwitcher extends StatelessWidget {
  const ProfileSwitcher({super.key});

  Color _color(ProfileType p) => switch (p) {
        ProfileType.movies => AppColors.movies,
        ProfileType.adult => AppColors.adult,
        ProfileType.youtube => AppColors.youtube,
      };

  void _showMenu(BuildContext context, GlobalKey key) {
    final app = context.read<AppState>();
    final list = app.visibleProfiles;
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    final offset = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final size = box?.size ?? const Size(44, 44);
    showMenu<ProfileType>(
      context: context,
      color: AppColors.surface2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      position: RelativeRect.fromLTRB(offset.dx, offset.dy + size.height + 4, offset.dx + size.width, offset.dy),
      items: [
        for (final p in list)
          PopupMenuItem<ProfileType>(
            value: p,
            child: Row(children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _color(p).withValues(alpha: .2), shape: BoxShape.circle),
                child: Text(p.letter, style: TextStyle(fontWeight: FontWeight.w800, color: _color(p))),
              ),
              const SizedBox(width: 12),
              Text(p.label, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (p == app.profile) ...[
                const Spacer(),
                const Icon(Icons.check, size: 18, color: AppColors.accent),
              ],
            ]),
          ),
      ],
    ).then((p) {
      if (p != null) app.setProfile(p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final key = GlobalKey();
    final p = app.profile;
    return FocusableActionDetector(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(TraversalDirection.down),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          _showMenu(context, key);
          return null;
        }),
      },
      child: Builder(builder: (context) {
        final focused = Focus.maybeOf(context)?.hasFocus ?? false;
        return GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: () => _showMenu(context, key),
          onLongPress: () => _showMenu(context, key),
          onVerticalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v < -80) app.cycleProfile(1); // drag up
            if (v > 80) app.cycleProfile(-1); // drag down
          },
          child: Tooltip(
            message: 'Tap/Select to switch profile. D-pad left/right also cycles profiles.',
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [_color(p), _color(p).withValues(alpha: .45)],
                ),
                boxShadow: [BoxShadow(color: _color(p).withValues(alpha: .35), blurRadius: 14, offset: const Offset(0, 4))],
                border: Border.all(color: focused ? Colors.white : Colors.white.withValues(alpha: .18), width: focused ? 2 : 1),
              ),
              child: Text(
                p.letter,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white),
              ),
            ),
          ),
        );
      }),
    );
  }
}
