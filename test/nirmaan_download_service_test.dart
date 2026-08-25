import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nirmaan_youtube_player/nirmaan_youtube_player.dart';

/// An id that youtube_explode rejects before any network call is made, so
/// these tests fail fast and stay deterministic offline.
const _unresolvableUrl = 'this is not a youtube url';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('nirmaan_downloads_test');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => call.method == 'getApplicationDocumentsDirectory'
          ? tempDir.path
          : null,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    // Let any queued metadata write drain before the directory disappears,
    // so the teardown does not spam the log with expected write failures.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  NirmaanDownloadService newService() {
    final service = NirmaanDownloadService();
    addTearDown(service.dispose);
    return service;
  }

  Future<String?> attemptDownload(
    NirmaanDownloadService service, {
    String url = _unresolvableUrl,
    String lectureId = '42',
    void Function(NirmaanDownloadError)? onError,
  }) {
    return service.downloadYoutubeVideo(
      youtubeUrl: url,
      lectureId: lectureId,
      lectureIdInt: int.parse(lectureId),
      courseId: 7,
      title: 'Introduction',
      courseTitle: 'Flutter Foundations',
      thumbnailUrl: '',
      duration: '15:30',
      onError: onError,
    );
  }

  File offlineFile(String lectureId) =>
      File('${tempDir.path}/lectures/offline/course_7/$lectureId.mp4');

  group('failure reporting', () {
    test('a failed download returns null, records the error, fires onError',
        () async {
      final service = newService();
      NirmaanDownloadError? received;

      final path = await attemptDownload(
        service,
        onError: (error) => received = error,
      );

      expect(path, isNull, reason: 'a failed download resolves to null');
      expect(received, isNotNull, reason: 'onError must fire');
      expect(service.hasError('42'), isTrue);
      expect(service.errorFor('42'), same(received));

      // The download is no longer considered in flight.
      expect(service.isDownloading('42'), isFalse);
      expect(service.progressFor('42'), 0.0);
    });

    test('failure leaves no .mp4 and no .part behind', () async {
      final service = newService();
      await attemptDownload(service);

      expect(await offlineFile('42').exists(), isFalse);
      expect(await File('${offlineFile('42').path}.part').exists(), isFalse);
      expect(service.hasDownloadedSync('42'), isFalse);
    });

    test('the errors map notifies listeners', () async {
      final service = newService();
      final emitted = <Map<String, NirmaanDownloadError>>[];
      final sub = service.errors.stream.listen(emitted.add);
      addTearDown(sub.cancel);

      await attemptDownload(service);
      await Future<void>.delayed(Duration.zero);

      expect(emitted, isNotEmpty);
      expect(emitted.last.containsKey('42'), isTrue);
    });
  });

  group('clearing errors', () {
    test('clearError removes a single entry', () async {
      final service = newService();
      await attemptDownload(service);
      expect(service.hasError('42'), isTrue);

      service.clearError('42');

      expect(service.hasError('42'), isFalse);
      expect(service.errorFor('42'), isNull);
    });

    test('retrying clears the previous error before it runs', () async {
      final service = newService();
      await attemptDownload(service);
      expect(service.hasError('42'), isTrue);

      // The retry fails too, but the point is that the *old* entry is cleared
      // at the start rather than lingering next to the new one.
      var errorCountDuringRetry = 0;
      await attemptDownload(
        service,
        onError: (_) => errorCountDuringRetry++,
      );

      expect(errorCountDuringRetry, 1);
      expect(service.errors.length, 1);
    });

    test('clearAllErrors empties the map', () async {
      final service = newService();
      await attemptDownload(service, lectureId: '42');
      await attemptDownload(service, lectureId: '43');
      expect(service.errors.length, 2);

      service.clearAllErrors();

      expect(service.errors, isEmpty);
    });

    test('deleteDownload clears any recorded error', () async {
      final service = newService();
      await attemptDownload(service);
      expect(service.hasError('42'), isTrue);

      await service.deleteDownload('42');

      expect(service.hasError('42'), isFalse);
    });
  });

  group('partial-file handling', () {
    test('a stale .part from a previous run is swept on refresh', () async {
      final stale =
          File('${tempDir.path}/lectures/offline/course_7/99.mp4.part');
      await stale.parent.create(recursive: true);
      await stale.writeAsBytes(List<int>.filled(128, 1));

      final service = newService();
      await service.refreshDownloads();

      expect(
        await stale.exists(),
        isFalse,
        reason: 'orphaned .part files must not survive a refresh',
      );
    });

    test('an existing complete file short-circuits the download', () async {
      final existing = offlineFile('42');
      await existing.parent.create(recursive: true);
      await existing.writeAsBytes(List<int>.filled(1024, 7));

      final service = newService();
      final path = await attemptDownload(service);

      expect(path, existing.path, reason: 'the finished file is reused');
      expect(service.hasError('42'), isFalse);
      expect(await existing.exists(), isTrue);
      expect(service.progressFor('42'), 0.0);
    });
  });
}
