// lib/src/player/nirmaan_offline_captions.dart
//
// Caption support for the offline (local MP4) player.
//
// The mobile/macOS and Windows players are still separate implementations, so
// everything caption-related lives here and is called from both. That keeps
// the two from drifting the way the loading indicator and the play glyph
// already did.
//
// Captions are plain WebVTT files saved next to the MP4 as
// `<name>.<languageCode>.vtt` by NirmaanDownloadService. Nothing needs to be
// recorded anywhere else: the player finds them by looking beside the video.

import 'dart:io';

import '../models/nirmaan_caption_track.dart';

/// One caption file available to the offline player.
class NirmaanOfflineCaption {
  /// BCP-47 code, e.g. `"en"`.
  final String languageCode;

  /// Display label, e.g. `"English"`.
  final String label;

  /// Absolute path to the `.vtt` file on disk.
  final String path;

  const NirmaanOfflineCaption({
    required this.languageCode,
    required this.label,
    required this.path,
  });
}

/// Finds caption files sitting beside [videoPath].
///
/// `/…/42.mp4` matches `/…/42.en.vtt`, `/…/42.hi.vtt`, and so on. Returns an
/// empty list when the video has none, when the directory is unreadable, or
/// when [videoPath] is null — captions are never worth failing playback over.
Future<List<NirmaanOfflineCaption>> discoverOfflineCaptions(
  String? videoPath,
) async {
  if (videoPath == null || videoPath.isEmpty) return const [];

  try {
    final file = File(videoPath);
    final dir = file.parent;
    if (!await dir.exists()) return const [];

    final name = file.uri.pathSegments.last;
    final stem =
        name.endsWith('.mp4') ? name.substring(0, name.length - 4) : name;

    final found = <NirmaanOfflineCaption>[];

    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;

      final entryName = entity.uri.pathSegments.last;
      if (!entryName.startsWith('$stem.') || !entryName.endsWith('.vtt')) {
        continue;
      }

      // "42.en.vtt" → "en"
      final code = entryName.substring(
        stem.length + 1,
        entryName.length - 4,
      );
      if (code.isEmpty || code.contains('.')) continue;

      found.add(
        NirmaanOfflineCaption(
          languageCode: code,
          label: NirmaanCaptionTrack.nameForCode(code),
          path: entity.path,
        ),
      );
    }

    found.sort((a, b) => a.label.compareTo(b.label));
    return found;
  } catch (_) {
    return const [];
  }
}

/// Styles for the caption menu and the rendered cue text.
///
/// Mirrors the existing speed-menu styling so the control does not look
/// bolted on.
String buildOfflineCaptionCss() => '''
#cc-wrap{position:relative;}
#cc-btn-lbl{color:#fff;font-size:12px;font-weight:700;padding:5px 9px;background:rgba(0,0,0,.55);border:1px solid rgba(255,255,255,.20);border-radius:20px;cursor:pointer;user-select:none;letter-spacing:.04em;}
#cc-btn-lbl.on{color:#9D97FF;border-color:rgba(157,151,255,.55);}
#cc-menu{display:none;position:absolute;bottom:calc(100% + 6px);right:0;background:#111;border-radius:10px;overflow:hidden;box-shadow:0 4px 20px rgba(0,0,0,.6);min-width:130px;max-height:190px;overflow-y:auto;}
#cc-menu.open{display:block;}
.cc-item{padding:9px 14px;color:#fff;font-size:13px;cursor:pointer;display:flex;align-items:center;gap:8px;white-space:nowrap;}
.cc-item:hover{background:rgba(255,255,255,.08);}
.cc-item.active{color:#9D97FF;}
.cc-dot{width:6px;height:6px;border-radius:50%;background:#6C63FF;opacity:0;flex:none;}
.cc-item.active .cc-dot{opacity:1;}
video::cue{background:rgba(0,0,0,.72);color:#fff;font-size:.95em;line-height:1.35;}
''';

/// `<track>` elements for the `<video>`, served over the local HTTP server.
///
/// Nothing is marked `default` — captions start off, and the viewer opts in.
String buildOfflineCaptionTracks(
  List<NirmaanOfflineCaption> captions,
  int port,
) {
  if (captions.isEmpty) return '';

  return captions
      .map(
        (c) => '<track kind="subtitles" '
            'src="http://127.0.0.1:$port/captions/${c.languageCode}.vtt" '
            'srclang="${c.languageCode}" '
            'label="${_escapeAttribute(c.label)}">',
      )
      .join('\n    ');
}

/// The CC button and its language menu. Empty when the video has no captions,
/// so the control simply does not appear.
String buildOfflineCaptionControl(List<NirmaanOfflineCaption> captions) {
  if (captions.isEmpty) return '';

  final items = StringBuffer()
    ..write('<div class="cc-item active" data-lang=""><span class="cc-dot">'
        '</span>Off</div>');

  for (final c in captions) {
    items.write(
      '<div class="cc-item" data-lang="${c.languageCode}">'
      '<span class="cc-dot"></span>${_escapeHtml(c.label)}</div>',
    );
  }

  return '''
      <div id="cc-wrap">
        <div id="cc-btn-lbl" title="Subtitles">CC</div>
        <div id="cc-menu">$items</div>
      </div>
''';
}

/// Wiring for the CC control. Empty when the video has no captions.
///
/// Assumes `vid` (the `<video>` element) is already in scope, matching how the
/// offline player's other control scripts are written.
String buildOfflineCaptionJs(List<NirmaanOfflineCaption> captions) {
  if (captions.isEmpty) return '';

  return '''
(function() {
  const ccBtn   = document.getElementById('cc-btn-lbl');
  const ccMenu  = document.getElementById('cc-menu');
  const ccItems = document.querySelectorAll('.cc-item');
  if (!ccBtn || !ccMenu) return;

  function applyCaptionLanguage(lang) {
    const tracks = vid.textTracks;
    for (let i = 0; i < tracks.length; i++) {
      // 'hidden' rather than 'disabled' for the inactive ones: it keeps cues
      // parsed so switching languages mid-playback is instant.
      tracks[i].mode = (lang && tracks[i].language === lang) ? 'showing' : 'hidden';
    }
    ccBtn.classList.toggle('on', !!lang);
  }

  ccBtn.addEventListener('click', function(e) {
    e.stopPropagation();
    ccMenu.classList.toggle('open');
  });

  ccItems.forEach(function(item) {
    item.addEventListener('click', function(e) {
      e.stopPropagation();
      ccItems.forEach(function(other) { other.classList.remove('active'); });
      item.classList.add('active');
      applyCaptionLanguage(item.getAttribute('data-lang') || '');
      ccMenu.classList.remove('open');
    });
  });

  document.addEventListener('click', function() {
    ccMenu.classList.remove('open');
  });

  // Text tracks are not always populated the instant the markup parses.
  applyCaptionLanguage('');
  vid.addEventListener('loadedmetadata', function() {
    const active = document.querySelector('.cc-item.active');
    applyCaptionLanguage(active ? (active.getAttribute('data-lang') || '') : '');
  });
})();
''';
}

String _escapeHtml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

String _escapeAttribute(String value) =>
    _escapeHtml(value).replaceAll('"', '&quot;');
