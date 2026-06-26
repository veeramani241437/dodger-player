import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';

class AudioExtractorService {
  /// Extracts the audio track from a video file into a mono 16kHz WAV file.
  /// Supports starting offset and duration configuration.
  static Future<File?> extractAudio(String videoPath, {int startSeconds = 0, int durationSeconds = 30}) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final videoFile = File(videoPath);
      if (!await videoFile.exists()) {
        print("[Audio Extractor] Video file does not exist: $videoPath");
        return null;
      }

      final videoName = videoPath.split('/').last;
      final cacheName = "${videoName}_${startSeconds}s_${durationSeconds}s.wav";
      final File outputFile = File("${tempDir.path}/$cacheName");

      // If already cached, return it directly
      if (await outputFile.exists()) {
        print("[Audio Extractor] Found cached audio at: ${outputFile.path}");
        return outputFile;
      }

      print("[Audio Extractor] Extracting audio slice from $videoPath (${startSeconds}s - ${startSeconds + durationSeconds}s)...");
      
      final String cmd = "-y -ss $startSeconds -t $durationSeconds -i \"$videoPath\" -vn -acodec pcm_s16le -ar 16000 -ac 1 \"${outputFile.path}\"";

      final session = await FFmpegKit.execute(cmd);
      final returnCode = await session.getReturnCode();

      if (ReturnCode.isSuccess(returnCode)) {
        print("[Audio Extractor] Extraction successful: ${outputFile.path}");
        return outputFile;
      } else {
        final logs = await session.getLogs();
        print("[Audio Extractor] Extraction failed. Logs:");
        for (var log in logs) {
          print("FFmpeg Log: ${log.getMessage()}");
        }
        return null;
      }
    } catch (e) {
      print("[Audio Extractor] Error extracting audio: $e");
      return null;
    }
  }

  /// Clears all cached WAV files in the temp directory.
  static Future<void> clearCache() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final dir = Directory(tempDir.path);
      if (await dir.exists()) {
        final entities = await dir.list().toList();
        for (var entity in entities) {
          if (entity is File && entity.path.endsWith(".wav")) {
            await entity.delete();
          }
        }
        print("[Audio Extractor] Audio cache cleared.");
      }
    } catch (e) {
      print("[Audio Extractor] Error clearing cache: $e");
    }
  }
}
