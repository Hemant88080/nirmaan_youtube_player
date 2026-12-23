// lib/src/models/offline_lecture.dart
//
// Simple plain-Dart model persisted as a JSON list in the app documents
// directory. No Hive, no code-gen.

class OfflineLecture {
  final int lectureId;
  final int courseId;
  final String title;
  final String courseTitle;
  final String thumbnailUrl;
  final String youtubeUrl;
  final String localPath;
  final String duration;
  final DateTime downloadedAt;

  /// Quality this file was downloaded at, e.g. `"720p"`.
  ///
  /// Empty for records written before quality selection existed. Quality is
  /// fixed at download time — playing a saved file cannot change it.
  final String qualityLabel;

  /// Language codes of caption tracks saved alongside this video.
  ///
  /// Each has a `<lectureId>.<code>.vtt` file next to the MP4. Empty when no
  /// captions were requested or none were available.
  final List<String> captionLanguages;

  const OfflineLecture({
    required this.lectureId,
    required this.courseId,
    required this.title,
    required this.courseTitle,
    required this.thumbnailUrl,
    required this.youtubeUrl,
    required this.localPath,
    required this.duration,
    required this.downloadedAt,
    this.qualityLabel = '',
    this.captionLanguages = const [],
  });

  Map<String, dynamic> toJson() => {
        'lectureId': lectureId,
        'courseId': courseId,
        'title': title,
        'courseTitle': courseTitle,
        'thumbnailUrl': thumbnailUrl,
        'youtubeUrl': youtubeUrl,
        'localPath': localPath,
        'duration': duration,
        'downloadedAt': downloadedAt.toIso8601String(),
        'qualityLabel': qualityLabel,
        'captionLanguages': captionLanguages,
      };

  factory OfflineLecture.fromJson(Map<String, dynamic> j) => OfflineLecture(
        lectureId: (j['lectureId'] as num).toInt(),
        courseId: (j['courseId'] as num? ?? 0).toInt(),
        title: j['title'] as String? ?? '',
        courseTitle: j['courseTitle'] as String? ?? '',
        thumbnailUrl: j['thumbnailUrl'] as String? ?? '',
        youtubeUrl: j['youtubeUrl'] as String? ?? '',
        localPath: j['localPath'] as String? ?? '',
        duration: j['duration'] as String? ?? '--',
        downloadedAt: DateTime.tryParse(j['downloadedAt'] as String? ?? '') ??
            DateTime.now(),
        // Both fields post-date the original schema, so records written by
        // earlier versions simply have no entry for them.
        qualityLabel: j['qualityLabel'] as String? ?? '',
        captionLanguages: (j['captionLanguages'] as List?)
                ?.whereType<String>()
                .toList(growable: false) ??
            const [],
      );
}
