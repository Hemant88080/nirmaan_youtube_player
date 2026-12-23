// test/nirmaan_controls_autohide_test.dart
//
// Covers the paused-auto-hide configuration and the JavaScript it generates.
//
// The behaviour itself lives in JS inside the player templates and cannot be
// driven from Dart, so these tests pin the two things Dart owns: the config
// default, and the fact that the value actually reaches the generated page.

import 'package:flutter_test/flutter_test.dart';
import 'package:nirmaan_youtube_player/src/html/nirmaan_youtube_html.dart';

/// The config has five required fields that are irrelevant here; this keeps the
/// tests about auto-hide rather than about constructor boilerplate.
NirmaanYoutubeHtmlConfig _config({int? pausedMs, int? startAt}) {
  return NirmaanYoutubeHtmlConfig(
    videoId: 'dQw4w9WgXcQ',
    autoPlay: false,
    sourceName: 'test',
    bridgeType: NirmaanYoutubeBridgeType.inAppWebView,
    fullscreenType: NirmaanYoutubeFullscreenType.nativeFlutter,
    pausedAutoHideControlsMs: pausedMs ?? 2000,
    startAtSeconds: startAt ?? 0,
  );
}

void main() {
  group('pausedAutoHideControlsMs config', () {
    test('defaults to 2000ms', () {
      expect(_config().pausedAutoHideControlsMs, 2000);
    });

    test('is independent of autoHideControlsMs', () {
      final config = _config();
      expect(config.autoHideControlsMs, 3000);
      expect(
        config.pausedAutoHideControlsMs,
        isNot(config.autoHideControlsMs),
        reason: 'paused and playing are tuned separately on purpose',
      );
    });

    test('0 is accepted, meaning "keep controls up while paused"', () {
      expect(_config(pausedMs: 0).pausedAutoHideControlsMs, 0);
    });
  });

  group('generated player HTML', () {
    String htmlFor({int? pausedMs}) =>
        buildNirmaanYoutubeHtml(_config(pausedMs: pausedMs));

    test('emits the configured value into the page', () {
      expect(htmlFor(), contains('var PAUSED_AUTO_HIDE_MS = 2000;'));
      expect(
        htmlFor(pausedMs: 500),
        contains('var PAUSED_AUTO_HIDE_MS = 500;'),
      );
    });

    test('0 reaches the page so the JS can keep controls up', () {
      expect(htmlFor(pausedMs: 0), contains('var PAUSED_AUTO_HIDE_MS = 0;'));
    });

    test('ENDED keeps its controls while PAUSED auto-hides', () {
      final html = htmlFor();

      final pausedAt = html.indexOf('YT.PlayerState.PAUSED)');
      final endedAt = html.indexOf('YT.PlayerState.ENDED)');

      expect(pausedAt, greaterThan(-1), reason: 'PAUSED needs its own branch');
      expect(
        endedAt,
        greaterThan(pausedAt),
        reason: 'ENDED needs its own branch, not a shared one with PAUSED',
      );

      expect(
        html.substring(pausedAt, endedAt),
        contains('showControlsTemp()'),
        reason: 'a pause must arm the auto-hide timer',
      );
      expect(
        html.substring(endedAt, endedAt + 400),
        contains('forceShowControls()'),
        reason: 'ENDED must keep controls up so replay stays reachable',
      );
    });

    test('tracks whether playback has started', () {
      // Guards the "controls vanish before the first play" regression.
      expect(htmlFor(), contains('hasPlayed'));
    });
  });

  group('resume position', () {
    String htmlAt(int seconds) => buildNirmaanYoutubeHtml(
          _config(startAt: seconds),
        );

    test('defaults to starting at 0', () {
      expect(_config().startAtSeconds, 0);
      expect(htmlAt(0), contains('start: 0,'));
    });

    test('a resume point reaches the IFrame playerVars', () {
      // This is what stops a fullscreen relayout restarting the video: the
      // rebuilt page is told where to begin.
      expect(htmlAt(300), contains('start: 300,'));
    });
  });
}
