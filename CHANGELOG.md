# 2.2.0

**Fullscreen no longer restarts the video, plus download quality selection,
closed captions, controls that clear off a paused frame, and a Material-free
package.**

### Fullscreen keeps your place

Toggling fullscreen could restart the video from zero. The cause was outside the
fullscreen code: `buildPlatformYoutubePlayer()` accepted no `Key`, so when a host
app relaid out its tree in response to `onFullscreenChanged`, Flutter could not
match the player to its previous element. It destroyed the `State` — and with it
the local HTTP server and the WebView — then built a fresh page from the start.

Fixed from both directions:

- **`key` parameter.** Pass a `GlobalKey` and Flutter *moves* the existing
  element instead of recreating it. Nothing is torn down, so the toggle is also
  noticeably faster. See the example app.
- **Automatic resume.** Even when the player *is* rebuilt, playback picks up
  where it left off. The controller is owned by the host and outlives the
  player's `State`, so the last reported position is read back and handed to the
  new page. This needs no changes in your app.
- New `resumeFrom` parameter to set the resume point explicitly, or
  `Duration.zero` to always start from the beginning.

A position at or past the end of the video is ignored, so a finished video still
replays from the start rather than resuming at the end.

Not applied on Web, which is not a declared platform for this package.

### Controls auto-hide while paused

Pausing used to leave the controls on screen indefinitely, covering the frame.
They now fade out shortly after a pause and come back on tap, so a paused video
can actually be read.

- New `pausedAutoHideControlsMs`, default `2000`. Set it to `0` for the old
  behaviour of keeping the controls up for as long as playback is paused.
- Applies to the online and offline players alike. The offline player also
  clears its centre play glyph, which previously stayed put, so the frame is
  completely unobstructed.
- **Playback that has *ended* still keeps its controls**, so the replay button
  stays reachable.
- Auto-hide never applies before the first play, mid-scrub, or while the speed
  or captions menu is open.

### No longer depends on Material

The package now imports `package:flutter/widgets.dart` instead of
`package:flutter/material.dart`, which Flutter deprecated after 3.47 in favour
of the standalone `material_ui` package.

Rather than take on `material_ui` — a new dependency plus a Flutter SDK floor
for every consumer — the handful of Material symbols in use were replaced:
`Colors.black`/`Colors.white` became `Color` constants, and
`CircularProgressIndicator` became a small built-in spinner.

Two benefits beyond the deprecation: the package no longer pulls Material into
apps built on Cupertino or a custom design system, and the duplicated
error/placeholder surfaces across the player implementations are now one shared
widget. No API change, and the `flutter: ">=3.16.0"` constraint is unchanged.

### Quality

- `downloadYoutubeVideo()` takes `quality:` (`highest` / `medium` / `lowest`)
  and `streamTag:` to request one exact variant.
- New `availableQualities(url)` returns the variants a video actually offers —
  resolution, bitrate, file size, and whether the stream carries audio — so
  your UI can show real choices instead of fixed tiers.
- The chosen quality is recorded on `OfflineLecture.qualityLabel`.
- **Quality ceiling, stated plainly:** YouTube publishes muxed streams (video
  and audio together) only at low resolutions, often 360p. Higher resolutions
  exist solely as separate video-only and audio-only streams, which would need
  an FFmpeg-style muxer to combine. This package does not bundle one, so
  `highest` means the best *muxed* stream a video offers.

### Fixed: silent downloads

When a video published no muxed stream, the download silently fell back to a
**video-only stream and saved a file that plays with no sound**. That fallback
is now opt-in through `allowVideoOnlyFallback:`, which defaults to `false`, so
such a video fails with a clear explanation instead.

**This changes existing behaviour.** A video that previously "downloaded"
silently will now report an error. Pass `allowVideoOnlyFallback: true` to keep
the old behaviour. Files already saved this way stay silent — delete and
re-download them.

### Captions

- `availableCaptions(url)` lists a video's caption tracks.
- `captionLanguages:` on `downloadYoutubeVideo()` saves tracks alongside the
  video. YouTube serves WebVTT directly, so they are stored verbatim — no
  conversion step and no new dependency. Languages that are missing are skipped
  rather than failing the download.
- The offline player gains a **CC menu**, styled to match the existing speed
  menu, listing every saved language plus Off. It appears only when the video
  has captions. Caption files are found by looking beside the video, so nothing
  extra needs to be tracked.
- Online playback gains `showCaptions` and `captionLanguage` on
  `NirmaanYoutubeHtmlConfig`. Online runs inside YouTube's IFrame player, so
  YouTube draws its own captions and they cannot be restyled.
- `deleteDownload()` removes a video's caption files along with it.

Caption logic lives in one shared module used by both native players, rather
than being duplicated into each.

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