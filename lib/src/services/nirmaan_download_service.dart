// lib/src/services/nirmaan_download_service.dart
//
// Manages offline downloads for YouTube lectures.
// ─────────────────────────────────────────────────────────────────────────
//  v2.0.0 — pure Dart internals:
//    • GetX          → plain singleton + ReactiveList/ReactiveMap
//    • GetStorage    → JSON metadata file (auto-migrates old GetStorage data)
//    • Dio           → dart:io HttpClient (same headers/progress/cancel)
//  The public API — every method, field name, and `.stream` — is unchanged.
//
//  The typedef at the bottom keeps the old YoutubeDownloadService name
//  working so existing app code does not need to change.
// ─────────────────────────────────────────────────────────────────────────

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/offline_lecture.dart';
import '../reactive/reactive_types.dart';
import 'nirmaan_download_error.dart';

/// Thrown internally when a download is cancelled via [NirmaanDownloadService.cancelDownload].
class _DownloadCancelledException implements Exception {
  const _DownloadCancelledException();
}

/// Thrown internally when the stream manifest exposes nothing downloadable.
class _NoStreamsException implements Exception {
  const _NoStreamsException();
}

/// Thrown internally when the CDN answers with a non-2xx status.
///
/// Carries the status as an `int` so it can be surfaced on
/// [NirmaanDownloadError.statusCode] without parsing it back out of a message.
class _HttpStatusException implements Exception {
  const _HttpStatusException(this.statusCode, this.uri);

  final int statusCode;
  final Uri uri;

  @override
  String toString() => 'HTTP $statusCode for $uri';
}

/// Minimal cancel token: cancelling aborts the in-flight HTTP stream
/// immediately (no waiting for the next chunk).
class _CancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get isCancelled => _cancelled;

  void attach(void Function() onCancel) {
    _onCancel = onCancel;
    if (_cancelled) onCancel();
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _onCancel?.call();
  }
}

class NirmaanDownloadService {
  NirmaanDownloadService();

  static NirmaanDownloadService? _instance;

  /// The registered singleton. Throws if [register] (via
  /// `NirmaanYoutubePlayer.initialize()`) has not been called yet.
  static NirmaanDownloadService get I {
    final instance = _instance;
    if (instance == null) {
      throw StateError(
        'NirmaanDownloadService is not registered. '
        'Await NirmaanYoutubePlayer.initialize() before using it.',
      );
    }
    return instance;
  }

  /// Registers (or returns the already-registered) singleton and loads
  /// persisted download metadata in the background.
  static NirmaanDownloadService register() {
    final existing = _instance;
    if (existing != null) return existing;
    final service = NirmaanDownloadService();
    _instance = service;
    unawaited(service.refreshDownloads());
    return service;
  }

  final _yt = YoutubeExplode();

  static const _kMetadataFileName = 'nirmaan_offline_lectures.json';
  static const _kLegacyStorageKey = 'offline_lectures_v1';

  static const _kUserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/120.0.0.0 Safari/537.36';
  static const _kConnectTimeout = Duration(seconds: 30);
  static const _kStallTimeout = Duration(seconds: 60);

  final ReactiveList<OfflineLecture> downloads = ReactiveList<OfflineLecture>();
  final ReactiveMap<String, double> downloadProgress =
      ReactiveMap<String, double>();
  final ReactiveMap<String, bool> downloading = ReactiveMap<String, bool>();

  /// The last failure for each lecture id, keyed the same way as
  /// [downloadProgress] and [downloading].
  ///
  /// An entry is added when a download fails and removed when that download is
  /// retried, succeeds, is deleted, or [clearError] is called. Cancelling a
  /// download never adds an entry.
  ///
  /// Listen to `errors.stream` to drive per-item "failed — retry" UI in a list:
  ///
  /// ```dart
  /// StreamBuilder<Map<String, NirmaanDownloadError>>(
  ///   stream: service.errors.stream,
  ///   builder: (context, snapshot) {
  ///     final error = service.errorFor(lecture.id);
  ///     if (error == null) return const SizedBox.shrink();
  ///     return RetryTile(showRetry: error.isRetryable);
  ///   },
  /// )
  /// ```
  final ReactiveMap<String, NirmaanDownloadError> errors =
      ReactiveMap<String, NirmaanDownloadError>();

  final Map<String, _CancelToken> _cancelTokens = {};
  final Map<String, Future<String?>> _runningDownloads = {};

  // Serialises metadata writes so concurrent downloads never interleave
  // partial JSON on disk.
  Future<void> _writeQueue = Future.value();
  bool _metadataLoaded = false;
  bool _partsSwept = false;

  // ── Public query helpers ──────────────────────────────────────────────────

  bool isDownloading(String lectureId) => downloading[lectureId] == true;

  double progressFor(String lectureId) => downloadProgress[lectureId] ?? 0.0;

  /// The last failure recorded for [lectureId], or null if the most recent
  /// attempt did not fail.
  NirmaanDownloadError? errorFor(String lectureId) => errors[lectureId];

  /// Whether the most recent attempt for [lectureId] failed.
  bool hasError(String lectureId) => errors.containsKey(lectureId);

  /// Forgets the recorded failure for [lectureId], e.g. after the user
  /// dismisses an error row. Retrying the download clears it automatically.
  void clearError(String lectureId) {
    if (errors.remove(lectureId) != null) errors.refresh();
  }

  /// Forgets every recorded failure.
  void clearAllErrors() {
    if (errors.isEmpty) return;
    errors.clear();
    errors.refresh();
  }

  OfflineLecture? downloadedLecture(String lectureId) {
    for (final item in downloads) {
      if (item.lectureId.toString() == lectureId) return item;
    }
    return null;
  }

  bool hasDownloadedSync(String lectureId) =>
      downloadedLecture(lectureId) != null;

  // ── Download ──────────────────────────────────────────────────────────────

  /// Starts (or joins an already-running) download for [youtubeUrl].
  ///
  /// Returns the local MP4 path on success, or null on failure or cancellation.
  ///
  /// When the download fails, [onError] fires with a [NirmaanDownloadError]
  /// describing why, and the same error is stored in [errors] under
  /// [lectureId] until the next attempt. When the download is *cancelled*,
  /// neither happens — cancellation is user intent, not a failure — so a null
  /// return with no recorded error means "cancelled".
  Future<String?> downloadYoutubeVideo({
    required String youtubeUrl,
    required String lectureId,
    required int lectureIdInt,
    required int courseId,
    required String title,
    required String courseTitle,
    required String thumbnailUrl,
    required String duration,
    void Function(double)? onProgress,
    void Function(NirmaanDownloadError)? onError,
  }) {
    final running = _runningDownloads[lectureId];
    if (running != null) return running;

    final future = _downloadYoutubeVideo(
      youtubeUrl: youtubeUrl,
      lectureId: lectureId,
      lectureIdInt: lectureIdInt,
      courseId: courseId,
      title: title,
      courseTitle: courseTitle,
      thumbnailUrl: thumbnailUrl,
      duration: duration,
      onProgress: onProgress,
      onError: onError,
    );

    _runningDownloads[lectureId] = future;
    return future;
  }

  Future<String?> _downloadYoutubeVideo({
    required String youtubeUrl,
    required String lectureId,
    required int lectureIdInt,
    required int courseId,
    required String title,
    required String courseTitle,
    required String thumbnailUrl,
    required String duration,
    void Function(double)? onProgress,
    void Function(NirmaanDownloadError)? onError,
  }) async {
    _setDownloading(lectureId, true);
    _setProgress(lectureId, 0, onProgress);
    clearError(lectureId);

    // Tracks whether we got as far as opening the network stream. Until then a
    // file at the final path belongs to an earlier, complete download and must
    // never be deleted by our error handling.
    var startedTransfer = false;

    try {
      // Already downloaded?
      final existingPath = await getLocalPath(lectureId);
      if (existingPath != null) {
        _upsert(
          OfflineLecture(
            lectureId: lectureIdInt,
            courseId: courseId,
            title: title,
            courseTitle: courseTitle,
            thumbnailUrl: thumbnailUrl,
            youtubeUrl: youtubeUrl,
            localPath: existingPath,
            duration: duration,
            downloadedAt: DateTime.now(),
          ),
        );
        _setProgress(lectureId, 1, onProgress);
        return existingPath;
      }

      final filePath = await _offlinePathFor(lectureId, courseId: courseId);
      final file = File(filePath);
      await file.parent.create(recursive: true);

      // Because transfers stage through a `.part` file and are renamed onto
      // the final path only after the last byte arrives, a file sitting here
      // is guaranteed to be complete.
      if (await file.exists()) {
        _upsert(
          OfflineLecture(
            lectureId: lectureIdInt,
            courseId: courseId,
            title: title,
            courseTitle: courseTitle,
            thumbnailUrl: thumbnailUrl,
            youtubeUrl: youtubeUrl,
            localPath: filePath,
            duration: duration,
            downloadedAt: DateTime.now(),
          ),
        );
        _setProgress(lectureId, 1, onProgress);
        return filePath;
      }

      // Resolve best available muxed stream via youtube_explode_dart.
      // Muxed streams (audio+video in one file) simplify offline playback.
      // Some videos only expose progressive streams — fall back if muxed is empty.
      final video = await _yt.videos.get(youtubeUrl);
      final manifest = await _yt.videos.streamsClient.getManifest(video.id);

      final StreamInfo streamInfo;
      if (manifest.muxed.isNotEmpty) {
        streamInfo = manifest.muxed.withHighestBitrate();
      } else if (manifest.video.isNotEmpty) {
        streamInfo = manifest.video.withHighestBitrate();
      } else {
        throw const _NoStreamsException();
      }

      final cancelToken = _CancelToken();
      _cancelTokens[lectureId] = cancelToken;

      // Stage the transfer in a sibling `.part` file. A crash, a dropped
      // connection, or a force-quit can then never leave a truncated file at
      // the real path where a later run would mistake it for a finished
      // download.
      final partFile = File('$filePath.part');
      if (await partFile.exists()) await partFile.delete();

      startedTransfer = true;

      await _downloadToFile(
        url: Uri.parse(streamInfo.url.toString()),
        file: partFile,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          if (total <= 0) return;
          _setProgress(lectureId, received / total, onProgress);
        },
      );

      await partFile.rename(filePath);

      _upsert(
        OfflineLecture(
          lectureId: lectureIdInt,
          courseId: courseId,
          title: title,
          courseTitle: courseTitle,
          thumbnailUrl: thumbnailUrl,
          youtubeUrl: youtubeUrl,
          localPath: filePath,
          duration: duration,
          downloadedAt: DateTime.now(),
        ),
      );
      _setProgress(lectureId, 1, onProgress);
      return filePath;
    } on _DownloadCancelledException {
      await _discardPartial(
        lectureId,
        courseId: courseId,
        includeFinal: startedTransfer,
      );
      return null;
    } catch (e) {
      final error = _classify(e);
      debugPrint('NirmaanDownloadService: $error');
      await _discardPartial(
        lectureId,
        courseId: courseId,
        includeFinal: startedTransfer,
      );
      _setError(lectureId, error, onError);
      return null;
    } finally {
      _cancelTokens.remove(lectureId);
      _runningDownloads.remove(lectureId);
      _setDownloading(lectureId, false);
      downloadProgress.remove(lectureId);
      downloadProgress.refresh();
    }
  }

  /// Streams [url] to [file] with browser-like headers, progress reporting,
  /// immediate cancellation, and a stalled-connection timeout.
  Future<void> _downloadToFile({
    required Uri url,
    required File file,
    required _CancelToken cancelToken,
    void Function(int received, int total)? onReceiveProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = _kConnectTimeout;
    IOSink? sink;

    try {
      final request = await client.getUrl(url);
      request.headers
        ..set(HttpHeaders.userAgentHeader, _kUserAgent)
        ..set(HttpHeaders.acceptHeader, '*/*')
        ..set(HttpHeaders.acceptLanguageHeader, 'en-US,en;q=0.9')
        ..set(HttpHeaders.refererHeader, 'https://www.youtube.com/');

      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _HttpStatusException(response.statusCode, url);
      }

      final total = response.contentLength; // -1 when unknown
      sink = file.openWrite();

      final completer = Completer<void>();
      var received = 0;

      // Abort if no data arrives for _kStallTimeout.
      final guarded = response.timeout(
        _kStallTimeout,
        onTimeout: (eventSink) => eventSink
            .addError(TimeoutException('Download stalled', _kStallTimeout)),
      );

      late final StreamSubscription<List<int>> subscription;
      subscription = guarded.listen(
        (chunk) {
          received += chunk.length;
          sink!.add(chunk);
          onReceiveProgress?.call(received, total);
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        onError: (Object e, StackTrace st) {
          if (!completer.isCompleted) completer.completeError(e, st);
        },
        cancelOnError: true,
      );

      cancelToken.attach(() {
        subscription.cancel();
        if (!completer.isCompleted) {
          completer.completeError(const _DownloadCancelledException());
        }
      });

      await completer.future;
      await sink.flush();
      await sink.close();
      sink = null;
    } finally {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      client.close(force: true);
    }
  }

  // ── Cancel ────────────────────────────────────────────────────────────────

  /// Cancel one (by id) or all active downloads (no id).
  void cancelDownload([String? lectureId]) {
    if (lectureId == null) {
      for (final token in _cancelTokens.values) {
        token.cancel();
      }
      return;
    }
    _cancelTokens[lectureId]?.cancel();
  }

  // ── Path resolution ───────────────────────────────────────────────────────

  /// Returns the path of a downloaded lecture, or null if not found.
  Future<String?> getLocalPath(String lectureId) async {
    await _ensureMetadataLoaded();

    final downloaded = downloadedLecture(lectureId);
    if (downloaded != null && await File(downloaded.localPath).exists()) {
      return downloaded.localPath;
    }

    final legacyPath = await _legacyOfflinePathFor(lectureId);
    if (await File(legacyPath).exists()) return legacyPath;

    return _findStoredPath(lectureId);
  }

  Future<bool> hasDownloaded(String lectureId) async =>
      await getLocalPath(lectureId) != null;

  // ── List & refresh ────────────────────────────────────────────────────────

  Future<List<OfflineLecture>> getAllDownloads() => refreshDownloads();

  Future<List<OfflineLecture>> refreshDownloads() async {
    await _sweepStalePartFiles();

    final raw = await _readMetadata();
    final all = <OfflineLecture>[];

    for (final item in raw) {
      try {
        if (item is Map) {
          all.add(OfflineLecture.fromJson(Map<String, dynamic>.from(item)));
        }
      } catch (e) {
        debugPrint('Skipping invalid offline lecture metadata: $e');
      }
    }

    final valid = <OfflineLecture>[];
    final staleIds = <int>[];

    for (final item in all) {
      if (await File(item.localPath).exists()) {
        valid.add(item);
      } else {
        staleIds.add(item.lectureId);
      }
    }

    _sortDownloads(valid);
    downloads.assignAll(valid);
    _metadataLoaded = true;

    if (staleIds.isNotEmpty) {
      _persistDownloads(valid);
    }

    return valid;
  }

  // ── Delete ────────────────────────────────────────────────────────────────

  Future<void> deleteDownload(String lectureId) async {
    cancelDownload(lectureId);
    clearError(lectureId);
    final paths = <String>{};
    final item = downloadedLecture(lectureId);
    if (item != null && item.localPath.isNotEmpty) paths.add(item.localPath);
    paths.add(await _legacyOfflinePathFor(lectureId));
    final foundPath = await _findStoredPath(lectureId);
    if (foundPath != null) paths.add(foundPath);

    for (final path in paths) {
      await _deleteIfExists(File(path));
      await _deleteIfExists(File('$path.part'));
    }

    _remove(lectureId);
  }

  Future<void> deleteAllDownloads() async {
    final items = List<OfflineLecture>.from(downloads);
    if (items.isEmpty) {
      await refreshDownloads();
      items.addAll(downloads);
    }
    for (final item in items) {
      await deleteDownload(item.lectureId.toString());
    }
  }

  // ── Metadata persistence (JSON file, replaces GetStorage) ─────────────────

  Future<File> _metadataFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_kMetadataFileName');
  }

  Future<void> _ensureMetadataLoaded() async {
    if (_metadataLoaded) return;
    await refreshDownloads();
  }

  Future<List<dynamic>> _readMetadata() async {
    try {
      final file = await _metadataFile();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is List) return decoded;
        return const [];
      }
      // One-time migration from the GetStorage container used before v2.0.0.
      return await _readLegacyGetStorageMetadata();
    } catch (e) {
      debugPrint('NirmaanDownloadService: failed to read metadata: $e');
      return const [];
    }
  }

  Future<List<dynamic>> _readLegacyGetStorageMetadata() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final legacy = File('${dir.path}/GetStorage.gs');
      if (!await legacy.exists()) return const [];

      final decoded = jsonDecode(await legacy.readAsString());
      if (decoded is! Map) return const [];

      final list = decoded[_kLegacyStorageKey];
      return list is List ? list : const [];
    } catch (_) {
      return const [];
    }
  }

  void _persistDownloads(List<OfflineLecture> list) {
    final payload =
        jsonEncode(list.map((item) => item.toJson()).toList(growable: false));
    _writeQueue = _writeQueue.then((_) async {
      try {
        final file = await _metadataFile();
        // Write to a temp file first so a crash mid-write never corrupts
        // the existing metadata.
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(payload, flush: true);
        await tmp.rename(file.path);
      } catch (e) {
        debugPrint('NirmaanDownloadService: failed to persist metadata: $e');
      }
    });
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  Future<String> _offlinePathFor(String lectureId, {int? courseId}) async {
    final dir = await getApplicationDocumentsDirectory();
    if (courseId != null && courseId > 0) {
      return '${dir.path}/lectures/offline/course_$courseId/$lectureId.mp4';
    }
    return _legacyOfflinePathFromDir(dir.path, lectureId);
  }

  Future<String> _legacyOfflinePathFor(String lectureId) async {
    final dir = await getApplicationDocumentsDirectory();
    return _legacyOfflinePathFromDir(dir.path, lectureId);
  }

  String _legacyOfflinePathFromDir(String docsPath, String lectureId) {
    return '$docsPath/lectures/offline/$lectureId.mp4';
  }

  Future<String?> _findStoredPath(String lectureId) async {
    final dir = await getApplicationDocumentsDirectory();
    final offlineDir = Directory('${dir.path}/lectures/offline');
    if (!await offlineDir.exists()) return null;

    await for (final entity
        in offlineDir.list(recursive: true, followLinks: false)) {
      if (entity is File && entity.path.endsWith('/$lectureId.mp4')) {
        return entity.path;
      }
    }
    return null;
  }

  /// Removes the leftovers of a failed or cancelled transfer.
  ///
  /// `.part` files are always safe to delete — one only exists while a
  /// transfer is in flight or was abandoned. The finished `.mp4` is removed
  /// only when [includeFinal] is set, i.e. when this run had actually begun
  /// transferring; otherwise a file at that path belongs to an earlier,
  /// complete download and must be left alone.
  Future<void> _discardPartial(
    String lectureId, {
    int? courseId,
    bool includeFinal = true,
  }) async {
    final paths = <String>{
      await _offlinePathFor(lectureId, courseId: courseId),
      await _legacyOfflinePathFor(lectureId),
    };

    for (final path in paths) {
      await _deleteIfExists(File('$path.part'));
      if (includeFinal) await _deleteIfExists(File(path));
    }
  }

  Future<void> _deleteIfExists(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (e) {
      debugPrint('NirmaanDownloadService: could not delete ${file.path}: $e');
    }
  }

  /// Deletes `.part` files orphaned by a previous app run (a crash or a
  /// force-quit mid-download).
  ///
  /// Runs once per process. Skips any `.part` whose transfer is in flight now.
  Future<void> _sweepStalePartFiles() async {
    if (_partsSwept) return;
    _partsSwept = true;

    const suffix = '.mp4.part';
    try {
      final dir = await getApplicationDocumentsDirectory();
      final offlineDir = Directory('${dir.path}/lectures/offline');
      if (!await offlineDir.exists()) return;

      await for (final entity
          in offlineDir.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;

        final name = entity.uri.pathSegments.last;
        if (!name.endsWith(suffix)) continue;

        final lectureId = name.substring(0, name.length - suffix.length);
        if (downloading[lectureId] == true) continue;

        await _deleteIfExists(entity);
      }
    } catch (e) {
      debugPrint('NirmaanDownloadService: part-file sweep failed: $e');
    }
  }

  NirmaanDownloadError _classify(Object error) {
    if (error is _NoStreamsException) {
      return const NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.noStreamAvailable,
        message: 'This video exposes no downloadable stream.',
      );
    }
    if (error is _HttpStatusException) {
      return NirmaanDownloadError(
        kind: NirmaanDownloadErrorKind.httpError,
        message: 'The video server returned HTTP ${error.statusCode}.',
        cause: error,
        statusCode: error.statusCode,
      );
    }
    return NirmaanDownloadError.from(error);
  }

  void _setError(
    String lectureId,
    NirmaanDownloadError error,
    void Function(NirmaanDownloadError)? onError,
  ) {
    errors[lectureId] = error;
    errors.refresh();
    onError?.call(error);
  }

  void _setDownloading(String lectureId, bool value) {
    if (value) {
      downloading[lectureId] = true;
    } else {
      downloading.remove(lectureId);
    }
    downloading.refresh();
  }

  void _setProgress(
    String lectureId,
    double value,
    void Function(double)? onProgress,
  ) {
    final progress = value.clamp(0.0, 1.0).toDouble();
    downloadProgress[lectureId] = progress;
    downloadProgress.refresh();
    onProgress?.call(progress);
  }

  void _upsert(OfflineLecture lecture) {
    final list = downloads
        .where((item) => item.lectureId != lecture.lectureId)
        .toList()
      ..add(lecture);
    _sortDownloads(list);
    downloads.assignAll(list);
    _persistDownloads(list);
  }

  void _remove(String lectureId) {
    final list = downloads
        .where((item) => item.lectureId.toString() != lectureId)
        .toList();
    downloads.assignAll(list);
    _persistDownloads(list);
  }

  void _sortDownloads(List<OfflineLecture> list) {
    list.sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
  }

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Cancels active downloads and releases resources. The app-lifetime
  /// singleton normally never needs this; provided for tests and manual use.
  void dispose() {
    cancelDownload();
    _yt.close();
    downloads.close();
    downloadProgress.close();
    downloading.close();
    errors.close();
    if (identical(_instance, this)) _instance = null;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Backward-compat alias.
//  Existing app code that uses YoutubeDownloadService.I continues to compile
//  without any changes.
// ─────────────────────────────────────────────────────────────────────────────
typedef YoutubeDownloadService = NirmaanDownloadService;
