# 2.1.0

**Downloads now tell you why they failed, and can no longer leave a corrupt
file behind.**

- Added `NirmaanDownloadError` and `NirmaanDownloadErrorKind`, which classify a
  failure as `network`, `timeout`, `videoUnavailable`, `noStreamAvailable`,
  `httpError`, `storage`, `rateLimited`, or `unknown`. `isRetryable` tells you
  whether offering a Retry button makes sense.
- `downloadYoutubeVideo()` takes an optional `onError` callback.
- New `errors` reactive map on the service, alongside `downloadProgress` and
  `downloading`, plus `errorFor()`, `hasError()`, `clearError()`, and
  `clearAllErrors()`. Listen to `errors.stream` to drive per-item
  "failed — retry" state in a list. Entries clear automatically when a download
  is retried, succeeds, or is deleted.
- Cancelling a download is not treated as an error: it fires no `onError` and
  records nothing. A null return with no recorded error means "cancelled".
- **Fixed:** a download interrupted by a network failure left its partial file
  at the final path, and the *next* attempt saw that file, reported success,
  and handed the player a truncated video. Transfers now stage through a
  `.part` file and are renamed onto the final path only after the last byte
  arrives, so a file at the real path is always complete. This also covers
  crashes and force-quits, which no cleanup-on-error could have caught.
- Orphaned `.part` files from an interrupted previous run are swept once per
  app launch; in-flight transfers are left alone.
- `deleteDownload()` also removes any `.part` left for that lecture.

Upgrading is source-compatible — `onError` is optional and the existing
`Future<String?>` return is unchanged.

**Note for apps upgrading from 2.0.0:** any video already corrupted by the bug
above stays corrupted, since its size cannot be validated after the fact.
Deleting that download and fetching it again fixes it.

# 2.0.0

**Major internal rewrite — 3 dependencies removed, zero API changes for most apps.**

- Removed `get`, `get_storage`, and `dio` — the package no longer pulls GetX
  into your dependency tree. Only 4 dependencies remain, all platform plugins.
- `downloads`, `downloadProgress`, and `downloading` are now lightweight
  `ReactiveList`/`ReactiveMap` types with the same `.stream`, indexing, and
  `refresh()` surface as before. Code that listened to `.stream` or used
  `progressFor()`/`isDownloading()` needs no changes.
- Downloads now use `dart:io` `HttpClient` directly — same browser-like
  headers, progress callbacks, instant cancellation, plus a stalled-connection
  timeout. Cancelled downloads clean up their partial files. (Partial files
  from *failed* downloads were not cleaned up — fixed in 2.1.0.)
- Offline metadata is stored in a JSON file; existing GetStorage data is
  migrated automatically on first run — downloaded videos are preserved.
- Stream notifications are coalesced per microtask, so bursts of progress
  updates trigger fewer UI rebuilds.
- BREAKING (minor): the service no longer extends `GetxService` and no longer
  shows GetX snackbars on failure; handle user-facing error UI in your app.
- Removed the internal demo app (`lib/main.dart`) and ~1,700 lines of dead
  commented-out code from the player implementations — smaller package,
  faster analysis. The runnable demo lives in `example/`.
- Added a legal notice and responsible-use section to the README.

# 1.0.4

- Remove Web from declared platforms. Offline download requires `path_provider`
  which does not support Web, making the Web claim inaccurate. YouTube playback
  on Web still works if you use the package in a web project directly.

# 1.0.3

- Fix URL parser to support `youtube.com/live/VIDEO_ID` format (live streams now play correctly).

# 1.0.2

- Remove all hardcoded branding — player is now fully neutral by default (no text, no watermark).
  Brand text, watermark, and top-bar visibility are opt-in via `NirmaanYoutubeHtmlConfig`.
- Update `youtube_explode_dart` constraint to `^3.1.0` (fixes pub.dev dependency score).
- Fix dartdoc angle-bracket warnings in `NirmaanPlayerIcon`.
- Fix unnecessary braces in string interpolations (mobile/macOS and Windows offline player).
- Fix homepage URL in `pubspec.yaml`.

# 1.0.1

- Added a complete runnable example application.
- Improved README documentation and setup instructions.
- Added macOS support files for the example app.
- Cleaned generated Flutter files from the repository.
- Updated package publishing configuration.