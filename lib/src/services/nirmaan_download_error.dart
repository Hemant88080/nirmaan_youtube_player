// lib/src/services/nirmaan_download_error.dart
//
// Typed failure reporting for NirmaanDownloadService.
//
// Before v2.1.0 a failed download simply returned null, so callers could not
// tell "no internet" from "video is private" from "disk full". This file
// classifies the exceptions the download pipeline can throw into a small,
// stable set of kinds the host app can act on.
//
// Note: cancellation is NOT an error. Calling cancelDownload() is user intent,
// so it never produces a NirmaanDownloadError.

import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// The category of a download failure.
///
/// Switch on this to choose the message you show your users. The set is
/// deliberately small and stable — new kinds are only added in minor releases,
/// so always include a `default` branch.
enum NirmaanDownloadErrorKind {
  /// No connectivity, DNS failure, or the socket dropped mid-transfer.
  network,

  /// The connection could not be established within 30s, or the transfer
  /// stalled for 60s with no bytes arriving.
  timeout,

  /// YouTube will not serve this video: private, deleted, region-locked,
  /// age-restricted, or purchase-required.
  videoUnavailable,

  /// The stream manifest contained neither a muxed nor a video-only stream.
  noStreamAvailable,

  /// The CDN answered with a non-2xx status. See [NirmaanDownloadError.statusCode].
  httpError,

  /// Could not write to disk: storage full, permission denied, or the
  /// platform did not provide a documents directory.
  storage,

  /// YouTube is throttling requests from this client.
  rateLimited,

  /// Anything not covered above. Inspect [NirmaanDownloadError.cause].
  unknown,
}

/// Describes why a download failed.
///
/// Delivered through the `onError` callback of
/// `NirmaanDownloadService.downloadYoutubeVideo` and stored in
/// `NirmaanDownloadService.errors` until the download is retried, succeeds,
/// or the entry is cleared.
///
/// ```dart
/// onError: (error) {
///   final text = switch (error.kind) {
///     NirmaanDownloadErrorKind.network => 'No internet connection.',
///     NirmaanDownloadErrorKind.storage => 'Not enough space on your device.',
///     NirmaanDownloadErrorKind.videoUnavailable => 'This video is unavailable.',
///     _ => 'Download failed.',
///   };
///   showMySnackBar(text, showRetry: error.isRetryable);
/// }
/// ```
class NirmaanDownloadError {
  /// What category of failure this is.
  final NirmaanDownloadErrorKind kind;

  /// Developer-facing detail, useful in logs and bug reports.
  ///
  /// This is **not** intended for display to end users: it is English-only and
  /// may contain technical wording. Map [kind] to your own localised copy.
  final String message;

  /// The original exception, for your crash reporter or logger.
  final Object? cause;

  /// The HTTP status returned by the CDN. Only set when [kind] is
  /// [NirmaanDownloadErrorKind.httpError].
  final int? statusCode;

  const NirmaanDownloadError({
    required this.kind,
    required this.message,
    this.cause,
    this.statusCode,
  });

  /// Whether retrying the same download has a realistic chance of succeeding.
  ///
  /// True for transient conditions — connectivity, timeouts, throttling, and
  /// server-side HTTP failures. False for conditions a retry cannot fix, such
  /// as a private video or a full disk.
  ///
  /// HTTP 403 counts as retryable on purpose: YouTube's stream URLs are signed
  /// and time-limited, so a 403 part-way through a transfer usually means the
  /// URL expired rather than that access is denied. Retrying re-resolves the
  /// manifest and generally succeeds.
  bool get isRetryable {
    switch (kind) {
      case NirmaanDownloadErrorKind.network:
      case NirmaanDownloadErrorKind.timeout:
      case NirmaanDownloadErrorKind.rateLimited:
        return true;
      case NirmaanDownloadErrorKind.httpError:
        final code = statusCode;
        if (code == null) return false;
        return code == 403 || code == 408 || code == 429 || code >= 500;
      case NirmaanDownloadErrorKind.videoUnavailable:
      case NirmaanDownloadErrorKind.noStreamAvailable:
      case NirmaanDownloadErrorKind.storage:
      case NirmaanDownloadErrorKind.unknown:
        return false;
    }
  }

  /// Classifies an arbitrary exception thrown by the download pipeline.
  ///
  /// The service handles its own internal exception types before calling this;
  /// everything reaching here comes from `dart:io`, `path_provider`, or
  /// `youtube_explode_dart`.
  factory NirmaanDownloadError.from(Object error) {
    // ── dart:io / dart:async ────────────────────────────────────────────────
    if (error is SocketException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.network,
        message: 'Network unreachable: ${error.message}',
        cause: error,
      );
    }
    if (error is TimeoutException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.timeout,
        message: 'The download timed out.',
        cause: error,
      );
    }
    if (error is HandshakeException || error is TlsException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.network,
        message: 'Secure connection failed: $error',
        cause: error,
      );
    }
    if (error is FileSystemException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.storage,
        message: 'Could not write the video to storage: ${error.message}',
        cause: error,
      );
    }
    if (error is MissingPlatformDirectoryException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.storage,
        message: 'No documents directory is available on this platform.',
        cause: error,
      );
    }
    if (error is HttpException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.network,
        message: 'HTTP transport failure: ${error.message}',
        cause: error,
      );
    }

    // ── youtube_explode_dart ────────────────────────────────────────────────
    // VideoUnplayableException is the base of VideoUnavailableException and
    // VideoRequiresPurchaseException, so this one check covers all three.
    if (error is VideoUnplayableException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.videoUnavailable,
        message: 'YouTube will not serve this video: $error',
        cause: error,
      );
    }
    if (error is RequestLimitExceededException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.rateLimited,
        message: 'YouTube is rate-limiting requests. Try again later.',
        cause: error,
      );
    }
    if (error is TransientFailureException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.network,
        message: 'Temporary failure talking to YouTube: $error',
        cause: error,
      );
    }
    if (error is FatalFailureException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.unknown,
        message: 'YouTube returned an unexpected response: $error',
        cause: error,
      );
    }

    return NirmaanDownloadError(
      kind: NirmaanDownloadErrorKind.unknown,
      message: error.toString(),
      cause: error,
    );
  }

  @override
  String toString() {
    final code = statusCode == null ? '' : ' ($statusCode)';
    return 'NirmaanDownloadError(${kind.name}$code): $message';
  }
}
