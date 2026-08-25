// lib/src/nirmaan_youtube_player_init.dart
//
// Single-line initialiser. Since v2.0.0 the package is pure Dart internally —
// no GetX, no GetStorage — so initialisation is just registering the
// download-service singleton.

import 'services/nirmaan_download_service.dart';

/// One-call initialiser for the nirmaan_youtube_player package.
///
/// ```dart
/// // main.dart
/// void main() async {
///   WidgetsFlutterBinding.ensureInitialized();
///   await NirmaanYoutubePlayer.initialize();
///   runApp(const MyApp());
/// }
/// ```
///
/// After this you can use:
/// • [buildPlatformYoutubePlayer] — the player widget
/// • [NirmaanYoutubePlayer.downloadService] — download / cancel / delete
/// • [NirmaanDownloadService.I] — same service via the legacy accessor
abstract class NirmaanYoutubePlayer {
  // Private constructor — this class is never instantiated.
  NirmaanYoutubePlayer._();

  static bool _initialized = false;

  // ── Main entry point ──────────────────────────────────────────────────────

  /// Registers [NirmaanDownloadService] and loads persisted download
  /// metadata in the background.
  ///
  /// Safe to call multiple times — subsequent calls are no-ops.
  /// Must be awaited before calling [runApp].
  static Future<void> initialize() async {
    if (_initialized) return;

    NirmaanDownloadService.register();

    _initialized = true;
  }

  // ── Convenience accessors ─────────────────────────────────────────────────

  /// The offline download service singleton.
  ///
  /// Throws a [StateError] if [initialize] has not been called yet.
  static NirmaanDownloadService get downloadService {
    if (!_initialized) {
      throw StateError(
        'NirmaanYoutubePlayer.initialize() must be awaited before '
        'accessing downloadService.',
      );
    }
    return NirmaanDownloadService.I;
  }

  /// Whether [initialize] has already been called.
  static bool get isInitialized => _initialized;
}
