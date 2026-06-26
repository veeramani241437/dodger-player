import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

class TranscriptSegment {
  final int startMs;
  final int durationMs;
  final String text;

  TranscriptSegment({
    required this.startMs,
    required this.durationMs,
    required this.text,
  });

  int get endMs => startMs + durationMs;

  Map<String, dynamic> toJson() => {
        'startMs': startMs,
        'durationMs': durationMs,
        'text': text,
      };

  @override
  String toString() => "[$startMs ms - ${startMs + durationMs} ms]: $text";
}

class YouTubeTranscriptService {
  /// Extract YouTube Video ID from various URL formats
  static String? extractVideoId(String url) {
    if (url.contains("youtu.be/")) {
      final parts = url.split("youtu.be/");
      if (parts.length > 1) {
        return parts[1].split("?").first.split("/").first;
      }
    }
    final regExp = RegExp(
      r'^.*(?:(?:youtu\.be\/|v\/|vi\/|u\/\w\/|embed\/|shorts\/)|(?:(?:watch)?\?v(?:i)?=|\&v(?:i)?=))([^#\&\?]*).*',
      caseSensitive: false,
      multiLine: false,
    );
    final match = regExp.firstMatch(url);
    if (match != null && match.groupCount >= 1) {
      return match.group(1);
    }
    return null;
  }

  /// Free translation web fallback using Google Translate API
  static Future<String> _translateText(String text, String targetLanguage) async {
    try {
      final url =
          "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=$targetLanguage&dt=t&q=${Uri.encodeComponent(text)}";
      final response = await http.get(
        Uri.parse(url),
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        },
      );
      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        final buffer = StringBuffer();
        for (var item in data[0]) {
          buffer.write(item[0]);
        }
        return buffer.toString().trim();
      }
    } catch (e) {
      print("[YouTube Transcript] Error translating text fallback: $e");
    }
    return text;
  }

  /// Fetches the transcript segments for a given YouTube Video ID.
  /// If possible, requests YouTube's auto-translation or translates English/source captions on-the-fly.
  static Future<List<TranscriptSegment>> fetchTranscript(
      String videoId, String targetLanguageCode) async {
    final List<TranscriptSegment> segments = [];
    final ytClient = yt.YoutubeExplode();
    try {
      print("[YouTube Transcript] Fetching closed caption manifest for: $videoId");
      final manifest = await ytClient.videos.closedCaptions.getManifest(videoId);
      if (manifest.tracks.isEmpty) {
        print("[YouTube Transcript] No caption tracks available for this video.");
        return [];
      }

      // Find best track (direct match first, then english, then first available)
      yt.ClosedCaptionTrackInfo? trackInfo;
      for (var track in manifest.tracks) {
        if (track.language.code == targetLanguageCode) {
          trackInfo = track;
          break;
        }
      }
      if (trackInfo == null) {
        for (var track in manifest.tracks) {
          if (track.language.code == 'en') {
            trackInfo = track;
            break;
          }
        }
      }
      trackInfo ??= manifest.tracks.first;

      print("[YouTube Transcript] Downloading caption track: ${trackInfo.language.name} (${trackInfo.language.code})");
      final cc = await ytClient.videos.closedCaptions.get(trackInfo);
      final isAlreadyTarget = trackInfo.language.code == targetLanguageCode;

      final captionsList = cc.captions.toList();
      final List<TranscriptSegment> tempSegments = [];

      // Concurrency helper to run batch translations in parallel
      Future<void> processBatch(int startIndex, int endIndex) async {
        final futures = <Future<TranscriptSegment>>[];
        for (var i = startIndex; i < endIndex; i++) {
          final caption = captionsList[i];
          futures.add(() async {
            final text = caption.text;
            final translated = isAlreadyTarget ? text : await _translateText(text, targetLanguageCode);
            return TranscriptSegment(
              startMs: caption.offset.inMilliseconds,
              durationMs: caption.duration.inMilliseconds,
              text: translated,
            );
          }());
        }
        final results = await Future.wait(futures);
        tempSegments.addAll(results);
      }

      const batchSize = 10;
      for (var i = 0; i < captionsList.length; i += batchSize) {
        final end = (i + batchSize) < captionsList.length ? (i + batchSize) : captionsList.length;
        await processBatch(i, end);
      }

      tempSegments.sort((a, b) => a.startMs.compareTo(b.startMs));
      segments.addAll(tempSegments);
      print("[YouTube Transcript] Parsed and translated ${segments.length} segments to $targetLanguageCode.");
    } catch (e) {
      print("[YouTube Transcript] Error fetching native captions: $e");
    } finally {
      ytClient.close();
    }

    return segments;
  }
}
