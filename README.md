# nirmaan_youtube_player

[![pub package](https://img.shields.io/pub/v/nirmaan_youtube_player.svg)](https://pub.dev/packages/nirmaan_youtube_player)
[![License](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)
[![Platforms](https://img.shields.io/badge/platforms-Android%20%7C%20iOS%20%7C%20macOS%20%7C%20Windows-4CAF50.svg)](#platform-support)

A Flutter package for presenting YouTube embeds and locally stored video in a consistent player experience across Android, iOS, macOS, and Windows.

> **Use responsibly:** Only play or download video that you own or are explicitly authorised to use. This package does not grant rights to access, download, redistribute, or bypass restrictions for third-party content. See the full [Legal notice](#legal-notice-and-responsible-use) before shipping an app with this package.

## Highlights

- One player API for Android, iOS, macOS, and Windows.
- YouTube IFrame playback with custom HTML-based controls — no YouTube branding shown by default.
- Local MP4 playback on all supported platforms.
- Offline video manager for starting, cancelling, listing, and removing saved videos.
- Download quality selection, with the real per-video options exposed to your UI.
- Closed captions saved for offline use, with a CC menu in the offline player.
- Playback controls for play, pause, seek, mute, speed, fullscreen, and progress.
- `ValueNotifier`-based controller — plain Flutter patterns, nothing extra to learn.
- Customisable offline-player icons and HTML player appearance.
- Offline video metadata persisted in app-managed storage automatically.

## Platform support

| Capability | Android | iOS | macOS | Windows |
|---|:---:|:---:|:---:|:---:|
| YouTube playback (live + VOD) | ✅ | ✅ | ✅ | ✅ |
| Local MP4 playback | ✅ | ✅ | ✅ | ✅ |
| Offline download management | ✅ | ✅ | ✅ | ✅ |
| Native fullscreen | ✅ | ✅ | ✅ | ✅ |
| Controller commands | ✅ | ✅ | ✅ | ✅ |

## Installation

### From pub.dev

Use this after the package has been published:

```yaml
dependencies:
  nirmaan_youtube_player: ^2.2.0
```

### From GitHub

Use this while testing a branch or before a pub.dev release:

```yaml
dependencies:
  nirmaan_youtube_player:
    git:
      url: https://github.com/Hemant88080/nirmaan_youtube_player.git
      ref: main
```

### From a local path

```yaml
dependencies:
  nirmaan_youtube_player:
    path: ../nirmaan_youtube_player
```

Then fetch packages:

```bash
flutter pub get
```

## Quick start

### 1. Initialise once

Call `NirmaanYoutubePlayer.initialize()` before `runApp()`. It prepares local storage and the offline download service.

```dart
import 'package:flutter/material.dart';
import 'package:nirmaan_youtube_player/nirmaan_youtube_player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NirmaanYoutubePlayer.initialize();

  runApp(const MyApp());
}
```

### 2. Display a video

```dart
class LessonPlayer extends StatefulWidget {
  const LessonPlayer({super.key});

  @override
  State<LessonPlayer> createState() => _LessonPlayerState();
}

class _LessonPlayerState extends State<LessonPlayer> {
  final NirmaanYoutubeController _controller = NirmaanYoutubeController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: buildPlatformYoutubePlayer(
        url: 'https://www.youtube.com/watch?v=YOUR_VIDEO_ID',
        controller: _controller,
        autoPlay: false,
      ),
    );
  }
}
```

Supported URL formats:

```text
https://www.youtube.com/watch?v=VIDEO_ID
https://youtu.be/VIDEO_ID
https://www.youtube.com/embed/VIDEO_ID
https://www.youtube.com/shorts/VIDEO_ID
https://www.youtube.com/live/VIDEO_ID
```

## Complete example application

A ready-to-add example app is available in [`example/lib/main.dart`](example/lib/main.dart).

The example demonstrates:

1. package initialisation;
2. online YouTube playback;
3. play, pause, mute, seek, and playback-speed controls;
4. downloading an authorised video for offline use;
5. switching automatically between online and local playback.

To run the example locally:

```bash
cd example
flutter create .
flutter pub get
flutter run
```

After Flutter creates the platform folders, apply the platform configuration below.

## Offline workflow

### Download an authorised video

`NirmaanDownloadService` returns the local MP4 path when a download completes. The path can be stored in your own lesson model or passed directly to the player.

```dart
final service = NirmaanYoutubePlayer.downloadService;

final localPath = await service.downloadYoutubeVideo(
  youtubeUrl: 'https://www.youtube.com/watch?v=YOUR_VIDEO_ID',
  lectureId: 'lesson-42',
  lectureIdInt: 42,
  courseId: 7,
  title: 'Introduction',
  courseTitle: 'Flutter Foundations',
  thumbnailUrl: 'https://example.com/lesson-42-thumbnail.jpg',
  duration: '15:30',
  onProgress: (progress) {
    debugPrint('Download: ${(progress * 100).toStringAsFixed(0)}%');
  },
);

if (localPath != null) {
  debugPrint('Saved to: $localPath');
}
```

### Play a saved video

Pass the returned local path to `localVideoPath`. When a non-null path is supplied, the package uses its local HTML5 player instead of the online YouTube player.

```dart
buildPlatformYoutubePlayer(
  url: 'https://www.youtube.com/watch?v=YOUR_VIDEO_ID',
  controller: _controller,
  autoPlay: true,
  localVideoPath: localPath,
);
```

### Choose a download quality

Ask the video what it offers, then let the user pick:

```dart
final options = await service.availableQualities(
  'https://www.youtube.com/watch?v=YOUR_VIDEO_ID',
);

for (final option in options) {
  debugPrint('${option.qualityLabel} • ${option.sizeLabel}');
}

await service.downloadYoutubeVideo(
  // ...
  streamTag: options.first.tag,
);
```

Or take a tier and let the package match it to whatever exists:

```dart
await service.downloadYoutubeVideo(
  // ...
  quality: NirmaanVideoQuality.lowest, // saves the user's data
);
```

`NirmaanVideoQuality` is `highest`, `medium`, or `lowest`. Tiers map onto the
variants that video actually has, so `highest` on a video published only at
360p means 360p — not an error. Quality is fixed at download time; playing a
saved file cannot change it. The label is kept on `OfflineLecture.qualityLabel`.

> **Quality ceiling.** YouTube publishes muxed streams — video and audio in one
> file — only at low resolutions, frequently 360p. Everything at 1080p and above
> exists solely as separate video-only and audio-only streams that must be
> merged with an FFmpeg-style muxer. This package deliberately does not bundle
> one, so `highest` means *the best muxed stream this video offers*. Use
> `availableQualities()` to show your users what is genuinely on offer.

**Silent-video protection.** Some videos publish no muxed stream at all. Saving
their video-only stream produces a file that plays with no sound, so the
download fails instead, with an error explaining why. If silent video is
genuinely acceptable, opt in:

```dart
await service.downloadYoutubeVideo(
  // ...
  allowVideoOnlyFallback: true,
);
```

### Download captions

```dart
final tracks = await service.availableCaptions(
  'https://www.youtube.com/watch?v=YOUR_VIDEO_ID',
);

await service.downloadYoutubeVideo(
  // ...
  captionLanguages: ['en', 'hi'],
);
```

Saved captions appear automatically in the offline player as a **CC menu**
beside the speed control, listing each language plus Off. There is nothing to
wire up — the player finds caption files sitting next to the video.

Requested languages that a video does not have are skipped rather than failing
the download, and `deleteDownload()` removes caption files along with the video.
`OfflineLecture.captionLanguages` lists what was saved.

For **online** playback, captions come from YouTube's own IFrame player:

```dart
buildNirmaanYoutubeHtml(
  NirmaanYoutubeHtmlConfig(
    // ...
    showCaptions: true,
    captionLanguage: 'en',
  ),
);
```

YouTube renders those itself, so they cannot be restyled — unlike the offline
player's captions, which are yours.

### Handle download failures

A failed download resolves to `null`. To find out **why** it failed, pass
`onError`:

```dart
await service.downloadYoutubeVideo(
  youtubeUrl: 'https://www.youtube.com/watch?v=YOUR_VIDEO_ID',
  lectureId: 'lesson-42',
  // ...
  onError: (NirmaanDownloadError error) {
    final message = switch (error.kind) {
      NirmaanDownloadErrorKind.network => 'No internet connection.',
      NirmaanDownloadErrorKind.timeout => 'The download timed out.',
      NirmaanDownloadErrorKind.videoUnavailable => 'This video is unavailable.',
      NirmaanDownloadErrorKind.storage => 'Not enough space on your device.',
      _ => 'The download failed.',
    };

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: error.isRetryable
            ? SnackBarAction(label: 'Retry', onPressed: _startDownload)
            : null,
      ),
    );
  },
);
```

`error.message` is developer-facing detail for your logs — show your own
localised copy to users, driven by `error.kind`.

`error.isRetryable` is `true` for transient conditions (connectivity, timeouts,
throttling, server-side HTTP failures) and `false` where a retry cannot help,
such as a private video or a full disk.

**Cancelling is not a failure.** `cancelDownload()` fires no `onError` and
records no error, so a `null` return with no recorded error means the user
cancelled.

#### Per-item error state in a list

For a course screen where each row needs its own "failed — retry" state, listen
to the `errors` map instead. It works exactly like `downloadProgress` and
`downloading`:

```dart
StreamBuilder<Map<String, NirmaanDownloadError>>(
  stream: service.errors.stream,
  builder: (context, snapshot) {
    final error = service.errorFor(lecture.id);
    if (error == null) return DownloadButton(lecture: lecture);
    return RetryRow(showRetry: error.isRetryable);
  },
)
```

Entries clear automatically when that download is retried, succeeds, or is
deleted. Clear one manually with `service.clearError(lectureId)`, or all of
them with `service.clearAllErrors()`.

| `NirmaanDownloadErrorKind` | Meaning | Retryable |
|---|---|:---:|
| `network` | No connectivity, DNS failure, or the socket dropped | ✅ |
| `timeout` | Connect timed out, or the transfer stalled | ✅ |
| `rateLimited` | YouTube is throttling this client | ✅ |
| `httpError` | Non-2xx from the CDN — see `statusCode` | 403/408/429/5xx |
| `videoUnavailable` | Private, deleted, region-locked, or age-restricted | ❌ |
| `noStreamAvailable` | The manifest exposed nothing downloadable | ❌ |
| `storage` | Disk full, permission denied, or no documents directory | ❌ |
| `unknown` | Unclassified — inspect `error.cause` | ❌ |

### Manage saved videos

```dart
final service = NirmaanYoutubePlayer.downloadService;

final isDownloaded = service.hasDownloadedSync('lesson-42');
final savedPath = await service.getLocalPath('lesson-42');

service.cancelDownload('lesson-42');
await service.deleteDownload('lesson-42');

final downloads = await service.getAllDownloads();
```

> Downloads are stored in the application documents directory. The exact file location is platform-dependent and should be treated as app-managed storage.

## Player controls

```dart
final controller = NirmaanYoutubeController();

await controller.play();
await controller.pause();
await controller.togglePlayPause();

await controller.mute();
await controller.unMute();
await controller.toggleMute();

await controller.seekTo(const Duration(seconds: 90));
await controller.seekForward10();
await controller.seekBackward10();
await controller.setPlaybackRate(1.5);
```

Listen for player state changes with `ValueListenableBuilder`:

```dart
ValueListenableBuilder<NirmaanYoutubeValue>(
  valueListenable: controller,
  builder: (context, value, child) {
    final label = value.isPlaying ? 'Playing' : 'Paused';
    return Text('$label • ${value.position.inSeconds}s');
  },
)
```

### Fullscreen and keeping your place

The player handles rotation and system UI itself, so `onFullscreenChanged` is a
**notification**, not a request for you to relayout. Apps that leave the player
where it is need nothing from this section.

If you *do* move the player — relaying out, or pushing a fullscreen route — pass
a `GlobalKey` so Flutter moves the existing player instead of rebuilding it:

```dart
final _playerKey = GlobalKey();

buildPlatformYoutubePlayer(
  key: _playerKey,            // survives a relayout intact
  url: video.youtubeUrl,
  controller: _controller,
  autoPlay: true,
)
```

Without the key, a relayout destroys the player's state — local server, WebView
and page included — and builds a new one. Playback still **resumes from the last
known position** in that case, because the position is read back from your
controller, so the video does not restart. The key simply avoids the teardown
entirely, which is also faster.

To control the resume point yourself:

```dart
buildPlatformYoutubePlayer(
  resumeFrom: const Duration(minutes: 5),  // or Duration.zero to always restart
  // ...
)
```

A saved position at or past the end of the video is ignored, so a finished video
replays from the beginning.

### Controls while paused

Pausing hides the controls after a short delay so the frame is left
unobstructed — useful when a viewer pauses to read a slide or take notes.
Tapping the video brings them back.

| Option | Default | Effect |
| --- | --- | --- |
| `autoHideControlsMs` | `3000` | Delay before hiding during playback |
| `pausedAutoHideControlsMs` | `2000` | Delay before hiding while paused; `0` keeps them up |

Controls are never hidden before the first play, while seeking, or while a menu
is open. Playback that has **ended** always keeps its controls, so the replay
button stays reachable.

## Platform configuration

The package uses a local loopback HTTP server on native platforms to serve the player page and local MP4 content. Complete the relevant setup once in the host application.

### Android

Add internet access and permit the app to load content from the local server.

**`android/app/src/main/AndroidManifest.xml`**

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET"/>

    <application
        android:name="${applicationName}"
        android:label="your_app"
        android:icon="@mipmap/ic_launcher"
        android:networkSecurityConfig="@xml/network_security_config"
        android:usesCleartextTraffic="true">
        <!-- existing application configuration -->
    </application>
</manifest>
```

**`android/app/src/main/res/xml/network_security_config.xml`**

```xml
<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
    <domain-config cleartextTrafficPermitted="true">
        <domain includeSubdomains="false">127.0.0.1</domain>
        <domain includeSubdomains="false">localhost</domain>
    </domain-config>
</network-security-config>
```

Use an Android `minSdk` of **19 or higher**.

### iOS

Add the following inside the root `<dict>` of **`ios/Runner/Info.plist`**:

```xml
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
</dict>

<key>io.flutter.embedded_views_preview</key>
<true/>
```

Use an iOS deployment target of **12.0 or higher**.

### macOS

Add local-network access in both **`macos/Runner/DebugProfile.entitlements`** and **`macos/Runner/Release.entitlements`**:

```xml
<key>com.apple.security.app-sandbox</key>
<true/>
<key>com.apple.security.network.server</key>
<true/>
<key>com.apple.security.network.client</key>
<true/>
```

Also add this inside the root `<dict>` in **`macos/Runner/Info.plist`**:

```xml
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
</dict>
```

Use a macOS deployment target of **10.14 or higher**.

### Windows

No code configuration is required. The machine running the app must have the Microsoft Edge **WebView2 Runtime** available. Windows 11 and up-to-date Windows 10 include it by default. For older machines, install it from [Microsoft's WebView2 page](https://developer.microsoft.com/microsoft-edge/webview2/).

## Customisation

### Offline-player icons

Replace any of the offline control icons using inline SVG or an image URL:

```dart
buildPlatformYoutubePlayer(
  url: 'https://www.youtube.com/watch?v=YOUR_VIDEO_ID',
  controller: _controller,
  autoPlay: false,
  offlineIcons: NirmaanPlayerIcons(
    play: NirmaanPlayerIcon.svg('<svg viewBox="0 0 24 24">...</svg>'),
    pause: NirmaanPlayerIcon.svg('<svg viewBox="0 0 24 24">...</svg>'),
    fullscreen: NirmaanPlayerIcon.image(
      'https://example.com/icons/fullscreen.png',
    ),
  ),
);
```

### Advanced HTML configuration

For full control over the HTML player output, use `NirmaanYoutubeHtmlConfig` with `buildNirmaanYoutubeHtml()`:

```dart
final html = buildNirmaanYoutubeHtml(
  NirmaanYoutubeHtmlConfig(
    videoId: 'YOUR_VIDEO_ID',
    autoPlay: false,
    sourceName: 'my-app',
    bridgeType: NirmaanYoutubeBridgeType.inAppWebView,
    fullscreenType: NirmaanYoutubeFullscreenType.nativeFlutter,
    brandText: 'My Academy',
    courseTitle: 'Flutter Foundations',
    showWatermark: true,
    watermarkText: 'INTERNAL USE',
    accentColor: '#FF6B6B',
    borderRadius: 12,
  ),
);
```

## Public API

| API | Purpose |
|---|---|
| `NirmaanYoutubePlayer.initialize()` | Initialises the package once before `runApp()`. |
| `NirmaanYoutubePlayer.downloadService` | Accesses the shared download service. |
| `buildPlatformYoutubePlayer(...)` | Builds the correct player implementation for the current platform. |
| `NirmaanYoutubeController` | Sends playback commands and exposes `NirmaanYoutubeValue`. |
| `NirmaanDownloadService` | Starts, tracks, cancels, lists, and removes offline downloads. |
| `NirmaanDownloadError` / `NirmaanDownloadErrorKind` | Describes why a download failed, and whether retrying is worthwhile. |
| `NirmaanVideoQuality` / `NirmaanStreamOption` | Selects a download quality, and describes the variants a video offers. |
| `NirmaanCaptionTrack` | A caption track available for a video or saved offline. |
| `OfflineLecture` | Model for persisted offline-video metadata. |
| `extractYoutubeVideoId(url)` | Extracts a YouTube video ID from a supported URL format. |
| `NirmaanPlayerIcons` | Replaces selected offline-player icons. |
| `NirmaanYoutubeHtmlConfig` | Configures the advanced HTML player builder. |

## Troubleshooting

### The player is blank on Android

Confirm that `INTERNET`, `usesCleartextTraffic`, and `network_security_config.xml` are present. Then run:

```bash
flutter clean
flutter pub get
flutter run
```

### The player is blank on iOS or macOS

Confirm that `NSAllowsLocalNetworking` is included in `Info.plist`. On macOS, also confirm that both client and server network entitlements are enabled.

### Windows shows a WebView2 error

Install or update the Microsoft Edge WebView2 Runtime, then restart the application.

### Offline playback does not start

Check that the local file still exists:

```dart
final path = await NirmaanYoutubePlayer.downloadService.getLocalPath('lesson-42');
debugPrint(path ?? 'File is not available');
```

### A download fails

Pass `onError` (see [Handle download failures](#handle-download-failures)) and
inspect `error.kind` — it distinguishes a connectivity problem from an
unavailable video from a full disk. `error.cause` carries the original
exception for your logs.

Otherwise, confirm that the URL is valid, the device has network access, and you are authorised to download the content. Availability may vary according to the source, the video's own restrictions, and the platform.

## Development

```bash
flutter pub get
dart format --set-exit-if-changed .
flutter analyze
flutter test
dart pub publish --dry-run
```

## Legal notice and responsible use

Read this section before shipping an application that uses this package.

### Independence

This is an independent open-source project. It is **not affiliated with, endorsed by,
or sponsored by YouTube, Google LLC, or any of their subsidiaries**. "YouTube" is a
trademark of Google LLC and is used here only to describe compatibility.

### Online playback

Online playback is delivered through **YouTube's official IFrame Player API**, which
is the mechanism YouTube provides for embedding videos in third-party applications.
Your application must still comply with the
[YouTube Terms of Service](https://www.youtube.com/t/terms) and the
[YouTube API Services Terms of Service](https://developers.google.com/youtube/terms/api-services-terms-of-service),
including their rules on embedding, advertising, and content presentation.

### Offline download

The download capability is a **technical tool intended only for content you have the
legal right to store offline** — for example:

- videos you created and uploaded yourself;
- videos for which you hold a written licence or the copyright owner's explicit permission;
- content distributed under a licence that permits offline copies.

Downloading YouTube content **without such rights may violate the YouTube Terms of
Service and copyright law in your jurisdiction**. This package does not verify
ownership or licences — that responsibility rests entirely with the application
developer and the end user. The package does not circumvent DRM, encryption, or any
technical protection measure; it cannot and does not download DRM-protected content.

### Your responsibilities as an app developer

1. Ensure every video offered for download in your app is content you are authorised to distribute offline.
2. Present your own terms of use to your end users where appropriate.
3. Monitor changes to YouTube's terms and applicable law; if a service's terms change, update or disable affected features in your app.
4. Do not use this package to build products whose primary purpose is unauthorised downloading of third-party content.

### No warranty and no liability

This software is provided **"as is"**, without warranty of any kind, as stated in the
[LICENSE](LICENSE). The authors and contributors accept **no liability for any misuse
of this package or for any violation of third-party terms or laws committed by
applications that embed it**. If any part of this package conflicts with the law in
your jurisdiction or with the terms of a service you use it with, you must not use
that part.

## Issues and contributions

Please report reproducible issues through the [GitHub issue tracker](https://github.com/Hemant88080/nirmaan_youtube_player/issues). Include the Flutter version, target platform, steps to reproduce, expected behaviour, and relevant logs.

## License

BSD 3-Clause License. See [LICENSE](LICENSE).
