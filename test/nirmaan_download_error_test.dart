import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nirmaan_youtube_player/nirmaan_youtube_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() {
  group('NirmaanDownloadError.from — classification', () {
    void expectKind(Object thrown, NirmaanDownloadErrorKind expected) {
      final error = NirmaanDownloadError.from(thrown);
      expect(
        error.kind,
        expected,
        reason: '${thrown.runtimeType} should classify as ${expected.name}',
      );
      expect(error.cause, same(thrown));
      expect(error.message, isNotEmpty);
    }

    test('dart:io transport failures map to network', () {
      expectKind(
        const SocketException('Connection refused'),
        NirmaanDownloadErrorKind.network,
      );
      expectKind(
        const HttpException('stream closed'),
        NirmaanDownloadErrorKind.network,
      );
    });

    test('timeouts map to timeout', () {
      expectKind(
        TimeoutException('Download stalled', const Duration(seconds: 60)),
        NirmaanDownloadErrorKind.timeout,
      );
    });

    test('filesystem failures map to storage', () {
      expectKind(
        const FileSystemException('No space left on device'),
        NirmaanDownloadErrorKind.storage,
      );
      expectKind(
        MissingPlatformDirectoryException('no documents dir'),
        NirmaanDownloadErrorKind.storage,
      );
    });

    test('every unplayable-video subtype maps to videoUnavailable', () {
      // VideoUnplayableException is the base class of the other two, so this
      // guards the single `is` check in the classifier against the hierarchy
      // changing underneath us.
      expectKind(
        VideoUnplayableException('private'),
        NirmaanDownloadErrorKind.videoUnavailable,
      );
      expectKind(
        VideoUnavailableException('deleted'),
        NirmaanDownloadErrorKind.videoUnavailable,
      );
      expectKind(
        VideoRequiresPurchaseException(VideoId('dQw4w9WgXcQ')),
        NirmaanDownloadErrorKind.videoUnavailable,
      );
    });

    test('youtube_explode failures map to their own kinds', () {
      expectKind(
        RequestLimitExceededException('429'),
        NirmaanDownloadErrorKind.rateLimited,
      );
      expectKind(
        TransientFailureException('retry later'),
        NirmaanDownloadErrorKind.network,
      );
      expectKind(
        FatalFailureException('bad response', 400),
        NirmaanDownloadErrorKind.unknown,
      );
    });

    test('anything unrecognised falls back to unknown', () {
      expectKind(ArgumentError('nope'), NirmaanDownloadErrorKind.unknown);
    });
  });

  group('NirmaanDownloadError.isRetryable', () {
    NirmaanDownloadError error(
      NirmaanDownloadErrorKind kind, {
      int? statusCode,
    }) =>
        NirmaanDownloadError(
          kind: kind,
          message: 'test',
          statusCode: statusCode,
        );

    test('transient conditions are retryable', () {
      expect(error(NirmaanDownloadErrorKind.network).isRetryable, isTrue);
      expect(error(NirmaanDownloadErrorKind.timeout).isRetryable, isTrue);
      expect(error(NirmaanDownloadErrorKind.rateLimited).isRetryable, isTrue);
    });

    test('permanent conditions are not retryable', () {
      expect(
        error(NirmaanDownloadErrorKind.videoUnavailable).isRetryable,
        isFalse,
      );
      expect(
        error(NirmaanDownloadErrorKind.noStreamAvailable).isRetryable,
        isFalse,
      );
      expect(error(NirmaanDownloadErrorKind.storage).isRetryable, isFalse);
      expect(error(NirmaanDownloadErrorKind.unknown).isRetryable, isFalse);
    });

    test('httpError retryability depends on the status code', () {
      const kind = NirmaanDownloadErrorKind.httpError;

      // 403 counts as retryable: YouTube's signed stream URLs expire, so a 403
      // mid-transfer means "stale URL", and retrying re-resolves the manifest.
      expect(error(kind, statusCode: 403).isRetryable, isTrue);
      expect(error(kind, statusCode: 408).isRetryable, isTrue);
      expect(error(kind, statusCode: 429).isRetryable, isTrue);
      expect(error(kind, statusCode: 500).isRetryable, isTrue);
      expect(error(kind, statusCode: 503).isRetryable, isTrue);

      expect(error(kind, statusCode: 400).isRetryable, isFalse);
      expect(error(kind, statusCode: 404).isRetryable, isFalse);
      expect(error(kind, statusCode: 410).isRetryable, isFalse);
      expect(error(kind).isRetryable, isFalse);
    });
  });

  test('toString includes the kind and the status code', () {
    const err = NirmaanDownloadError(
      kind: NirmaanDownloadErrorKind.httpError,
      message: 'The video server returned HTTP 403.',
      statusCode: 403,
    );
    expect(err.toString(), contains('httpError'));
    expect(err.toString(), contains('403'));
  });
}
