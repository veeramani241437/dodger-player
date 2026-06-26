import 'dart:io';
import 'package:permission_handler/permission_handler.dart';

class StorageIndexer {
  /// Request permissions and scan for local media files
  static Future<List<File>> scanMedia({required String mediaType}) async {
    // 1. Request permissions based on platform and version compatibility
    if (Platform.isAndroid) {
      bool hasManagePermission = false;
      try {
        final status = await Permission.manageExternalStorage.request();
        hasManagePermission = status.isGranted;
        if (hasManagePermission) {
          print("[Storage Indexer] Manage external storage permission granted.");
        }
      } catch (e) {
        print("[Storage Indexer] Failed to request manageExternalStorage: $e");
      }

      if (!hasManagePermission) {
        // Fallback for standard storage permissions (correct for Android 12 and below)
        if (await Permission.storage.request().isGranted) {
          print("[Storage Indexer] Standard storage permission granted.");
        } else {
          // Fallback for Android 13+ where Permission.storage is deprecated/denied by default
          if (await Permission.videos.request().isGranted ||
              await Permission.audio.request().isGranted ||
              await Permission.photos.request().isGranted) {
            print("[Storage Indexer] Media-specific permissions granted.");
          } else {
            print("[Storage Indexer] All storage and media permissions denied.");
            return [];
          }
        }
      }
    } else if (Platform.isMacOS) {
      print("[Storage Indexer] Scanning macOS user directories.");
    }

    final List<File> mediaFiles = [];
    final List<String> scanDirectories = [];

    // 2. Identify search paths
    if (Platform.isAndroid) {
      scanDirectories.addAll([
        "/storage/emulated/0/Download",
        "/storage/emulated/0/Movies",
        "/storage/emulated/0/Music",
        "/storage/emulated/0/DCIM",
        "/storage/emulated/0/Pictures",
        "/storage/emulated/0/Documents",
      ]);
    } else {
      // Desktop user directories
      final homeDir = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      if (homeDir != null) {
        scanDirectories.add("$homeDir/Downloads");
        scanDirectories.add("$homeDir/Documents");
        if (mediaType == "video") {
          scanDirectories.add("$homeDir/Movies");
        } else if (mediaType == "audio") {
          scanDirectories.add("$homeDir/Music");
        } else if (mediaType == "image") {
          scanDirectories.add("$homeDir/Pictures");
        }
      }
    }

    // Supported file extensions filter
    final Set<String> targetExtensions;
    if (mediaType == "video") {
      targetExtensions = {'.mp4', '.mkv', '.avi', '.webm', '.mov', '.flv'};
    } else if (mediaType == "audio") {
      targetExtensions = {'.mp3', '.wav', '.flac', '.aac', '.m4a'};
    } else {
      targetExtensions = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'};
    }

    // 3. Scan directories recursively
    for (final path in scanDirectories) {
      final dir = Directory(path);
      if (await dir.exists()) {
        try {
          await for (final entity in dir.list(recursive: true, followLinks: false)) {
            if (entity is File) {
              final filePath = entity.path;
              final lastDot = filePath.lastIndexOf('.');
              if (lastDot != -1) {
                final ext = filePath.substring(lastDot).toLowerCase();
                if (targetExtensions.contains(ext)) {
                  mediaFiles.add(entity);
                }
              }
            }
          }
        } catch (e) {
          // Gracefully skip restricted system subfolders
          print("[Storage Indexer] Skipped folder $path due to access control: $e");
        }
      }
    }

    print("[Storage Indexer] Found ${mediaFiles.length} local $mediaType files.");
    return mediaFiles;
  }
}
