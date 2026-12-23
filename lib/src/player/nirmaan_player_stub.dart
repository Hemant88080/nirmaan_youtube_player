// lib/src/player/nirmaan_player_stub.dart
//
// Stub used on unsupported platforms.
// Returns a plain black container so the app doesn't crash.

import 'package:flutter/widgets.dart';

import '../controller/nirmaan_youtube_controller.dart';
import '../html/nirmaan_player_icons.dart';
import 'nirmaan_player_placeholders.dart';

Widget buildPlatformYoutubePlayer({
  Key? key,
  required String url,
  required NirmaanYoutubeController controller,
  required bool autoPlay,
  ValueChanged<bool>? onFullscreenChanged,
  String? localVideoPath,
  NirmaanPlayerIcons offlineIcons = const NirmaanPlayerIcons(),
  Duration? resumeFrom,
}) {
  return NirmaanPlayerMessage(key: key, 'Unsupported platform');
}
