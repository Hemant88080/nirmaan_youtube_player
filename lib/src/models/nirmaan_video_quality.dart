// lib/src/models/nirmaan_video_quality.dart
//
// Quality selection for offline downloads.
//
// IMPORTANT CEILING: YouTube serves "muxed" streams (video and audio in one
// file) only at the lower resolutions — typically 360p, sometimes 720p.
// Everything at 1080p and above is DASH: separate video-only and audio-only
// streams that would have to be merged with a muxer such as FFmpeg. This
// package deliberately does not bundle one, so the highest quality offered
// here is the best muxed stream the video actually exposes.
//
// Use availableQualities() to show real options rather than promising tiers
// that may not exist for a given video.

/// How to pick among the qualities a video actually offers.
///
/// Tiers map onto whatever streams exist for that video, so `highest` on a
/// video that only publishes 360p means 360p — not a failure.
enum NirmaanVideoQuality {
  /// The best muxed stream available. Largest file.
  highest,

  /// The middle option when three or more exist, otherwise the best.
  medium,

  /// The smallest stream available. Least data used.
  lowest,
}

/// One downloadable variant of a video.
///
/// Obtain these from `NirmaanDownloadService.availableQualities()` and pass
/// [tag] back as `streamTag` to download that exact variant.
class NirmaanStreamOption {
  /// Stable identifier for this variant (YouTube's itag), used to request
  /// this exact stream later.
  final String tag;

  /// Human-readable quality, e.g. `"720p"`.
  final String qualityLabel;

  /// Pixel dimensions. Zero when YouTube did not report them.
  final int width;
  final int height;

  /// Average bitrate in bits per second.
  final int bitsPerSecond;

  /// Total size of the stream in bytes. Zero when not reported.
  final int sizeBytes;

  /// Whether this stream carries an audio track.
  ///
  /// A stream with `hasAudio == false` plays silently. The download service
  /// refuses these unless `allowVideoOnlyFallback` is explicitly enabled.
  final bool hasAudio;

  const NirmaanStreamOption({
    required this.tag,
    required this.qualityLabel,
    required this.width,
    required this.height,
    required this.bitsPerSecond,
    required this.sizeBytes,
    required this.hasAudio,
  });

  /// Size rendered for display, e.g. `"45.2 MB"`. Empty when size is unknown.
  String get sizeLabel {
    if (sizeBytes <= 0) return '';
    const mb = 1024 * 1024;
    if (sizeBytes >= mb * 1024) {
      return '${(sizeBytes / (mb * 1024)).toStringAsFixed(1)} GB';
    }
    return '${(sizeBytes / mb).toStringAsFixed(1)} MB';
  }

  @override
  String toString() => 'NirmaanStreamOption($qualityLabel, tag $tag, '
      '${hasAudio ? 'with' : 'no'} audio${sizeLabel.isEmpty ? '' : ', $sizeLabel'})';
}
