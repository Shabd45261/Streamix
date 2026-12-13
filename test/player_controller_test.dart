import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:streamix_app/app_state.dart';
import 'package:streamix_app/player/player_controller.dart';
import 'package:streamix_app/player_session.dart';

void main() {
  group('PlayerController contract', () {
    test('PlayerSession is the app implementation', () {
      final session = PlayerSession(AppState());
      expect(session, isA<PlayerController>());
    });

    test('state is safe before a video exists', () {
      final session = PlayerSession(AppState());
      expect(session.hasVideo, isFalse);
      expect(session.isPlaying, isFalse);
      expect(session.position, Duration.zero);
      expect(session.duration, Duration.zero);
      expect(session.aspectRatio, closeTo(16 / 9, .001));
      expect(session.videoSize, Size.zero);
      expect(session.buffered, isEmpty);
      expect(session.playbackTicker, isA<Listenable>());
      // No engine: commands are no-ops rather than crashes.
      session.play();
      session.pause();
      session.togglePlay();
    });

    test('capabilities follow the loaded sources', () {
      final session = PlayerSession(AppState());
      expect(session.capabilities.supportsSpeed, isTrue);
      expect(session.capabilities.hasQualityList, isFalse);
      expect(session.capabilities.hasAudioTracks, isFalse);
      expect(session.capabilities.hasChapters, isFalse);
      expect(session.capabilities.supportsPiP, isFalse);
    });

    test('volume clamps and mute is independent', () {
      final session = PlayerSession(AppState());
      expect(session.volume, 1.0);
      expect(session.muted, isFalse);

      session.setVolume(.4);
      expect(session.volume, closeTo(.4, .001));
      expect(session.muted, isFalse);

      session.setMuted(true);
      expect(session.muted, isTrue);
      // Unmuting restores the stored level, not full blast.
      session.setMuted(false);
      expect(session.volume, closeTo(.4, .001));

      session.setVolume(2);
      expect(session.volume, 1.0);
      session.setVolume(-1);
      expect(session.volume, 0.0);
      expect(session.muted, isFalse);
    });
  });
}
