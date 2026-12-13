import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../profiles/profile_scope.dart';
import '../theme.dart';
import 'profile_switcher.dart';
import 'youtube_account_action.dart';

/// The one shell header: a single profile avatar (also the origin of the
/// profile-switch reveal), the STREAMIX wordmark with the active profile's
/// identity line, and the buttons declared in the spec's `headerActions`.
///
/// The shell renders it above the pager for every tab except Shorts, which
/// stays immersive, and it owns the status-bar inset: top = view padding +
/// [Space.m]. Screens below it get `MediaQuery.removePadding(removeTop:)`
/// from the shell, so nothing double-pads.
class AppHeader extends StatelessWidget {
  /// Attached to the avatar so the shell can find the reveal's origin.
  final GlobalKey avatarKey;

  /// Header button ids the shell should turn into navigation
  /// (`search`, `history`, …). The `account` action renders itself.
  final ValueChanged<String> onAction;

  const AppHeader({super.key, required this.avatarKey, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final spec = ProfileScope.of(context);
    final top = MediaQuery.paddingOf(context).top + Space.m;
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.l, top, Space.s, Space.s),
      child: Row(children: [
        ProfileSwitcher(key: avatarKey),
        const SizedBox(width: 10),
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('STREAMIX', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 2)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(spec.icon, size: 12, color: AppColors.muted),
            const SizedBox(width: 4),
            Text(spec.displayName, style: const TextStyle(fontSize: 10.5, color: AppColors.muted, letterSpacing: .4)),
          ]),
        ]),
        const Spacer(),
        for (final action in spec.headerActions)
          if (action.id == 'account')
            const YoutubeAccountAction()
          else
            IconButton(
              tooltip: action.tooltip,
              icon: Icon(action.icon, size: 22),
              onPressed: () => onAction(action.id),
            ),
      ]),
    );
  }
}
