import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../player_session.dart';
import 'ad_overlay.dart';

/// Hosts the pre-roll above every route.
///
/// The ad is triggered from [PlayerSession.open], right before the player
/// route is pushed. A host inside the shell would render behind that route
/// (the ad played on the home screen while the movie was already running), so
/// this one sits in `MaterialApp.builder`, above the Navigator.
class AdHost extends StatelessWidget {
  const AdHost({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (!app.showAd) return const SizedBox.shrink();
    return Positioned.fill(
      child: AdOverlay(
        key: ValueKey('ad-${app.adSerial}'),
        reason: app.adReason,
        onClose: () {
          final wasVideo = app.adReason == 'video';
          app.closeAd();
          if (wasVideo) {
            final player = context.read<PlayerSession>();
            if (player.hasVideo && !player.isPlaying) player.play();
          }
        },
      ),
    );
  }
}
