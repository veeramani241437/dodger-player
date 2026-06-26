import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:dodger/core/services/storage_indexer.dart';

class FileManagerViewport extends StatefulWidget {
  final Function(String) onPlayStream;
  final Function(String) onViewImage;

  const FileManagerViewport({
    super.key,
    required this.onPlayStream,
    required this.onViewImage,
  });

  @override
  State<FileManagerViewport> createState() => _FileManagerViewportState();
}

class _FileManagerViewportState extends State<FileManagerViewport> {
  List<File> _videos = [];
  List<File> _audios = [];
  List<File> _images = [];
  bool _isScanning = false;
  String _searchQuery = "";
  bool _isGridView = true;

  // Selected category filter: 'all', 'video', 'audio', 'image'
  String _selectedCategory = "all";

  @override
  void initState() {
    super.initState();
    _scanMedia();
  }

  Future<void> _scanMedia() async {
    if (mounted) {
      setState(() {
        _isScanning = true;
      });
    }

    try {
      final videos = await StorageIndexer.scanMedia(mediaType: "video");
      final audios = await StorageIndexer.scanMedia(mediaType: "audio");
      final images = await StorageIndexer.scanMedia(mediaType: "image");

      if (mounted) {
        setState(() {
          _videos = videos;
          _audios = audios;
          _images = images;
        });
      }
    } catch (e) {
      print("[FileManager] Scan error: $e");
    } finally {
      if (mounted) {
        setState(() {
          _isScanning = false;
        });
      }
    }
  }

  List<File> _getCurrentFiles() {
    List<File> files = [];
    if (_selectedCategory == "all" || _selectedCategory == "video") {
      files.addAll(_videos);
    }
    if (_selectedCategory == "all" || _selectedCategory == "audio") {
      files.addAll(_audios);
    }
    if (_selectedCategory == "all" || _selectedCategory == "image") {
      files.addAll(_images);
    }

    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      files = files.where((file) {
        final name = file.path.split('/').last.toLowerCase();
        return name.contains(query);
      }).toList();
    }

    // Sort by name
    files.sort((a, b) => a.path.split('/').last.compareTo(b.path.split('/').last));
    return files;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentFiles = _getCurrentFiles();

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(isDark),
            _buildSearchBar(isDark),
            _buildCategoryGrid(isDark),
            _buildToolbar(isDark, currentFiles.length),
            Expanded(
              child: _isScanning
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF6C63FF),
                      ),
                    )
                  : currentFiles.isEmpty
                      ? _buildEmptyState(isDark)
                      : _buildFilesList(isDark, currentFiles),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showImportDialog,
        backgroundColor: const Color(0xFF6C63FF),
        elevation: 6,
        child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
      ),
    );
  }

  Widget _buildHeader(bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "My Files",
                style: GoogleFonts.outfit(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                "Documents style manager",
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  color: isDark ? Colors.white60 : Colors.black54,
                ),
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                icon: Icon(
                  Icons.sync_rounded,
                  color: const Color(0xFF6C63FF),
                  size: 24,
                ),
                onPressed: _isScanning ? null : _scanMedia,
              ),
            ],
          )
        ],
      ),
    );
  }

  Widget _buildSearchBar(bool isDark) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      height: 44,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1F2E).withOpacity(0.6) : const Color(0xFFEFEFF4),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.white.withOpacity(0.05) : Colors.black.withOpacity(0.05),
        ),
      ),
      child: Center(
        child: TextField(
          style: GoogleFonts.outfit(fontSize: 14, color: isDark ? Colors.white : Colors.black87),
          decoration: InputDecoration(
            hintText: "Search files",
            hintStyle: TextStyle(
              color: isDark ? Colors.white24 : Colors.black38,
              fontSize: 13,
            ),
            prefixIcon: Icon(Icons.search_rounded, size: 18, color: isDark ? Colors.white30 : Colors.black38),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
          ),
          onChanged: (val) {
            setState(() {
              _searchQuery = val;
            });
          },
        ),
      ),
    );
  }

  Widget _buildCategoryGrid(bool isDark) {
    return Container(
      height: 90,
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _buildCategoryCard("All Files", "all", Icons.folder_copy_rounded, const Color(0xFF6C63FF), isDark),
          _buildCategoryCard("Videos", "video", Icons.video_library_rounded, const Color(0xFF00D2FF), isDark),
          _buildCategoryCard("Audios", "audio", Icons.audiotrack_rounded, const Color(0xFFFF007A), isDark),
          _buildCategoryCard("Images", "image", Icons.image_rounded, const Color(0xFFFEC260), isDark),
        ],
      ),
    );
  }

  Widget _buildCategoryCard(String title, String category, IconData icon, Color color, bool isDark) {
    final isSelected = _selectedCategory == category;

    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedCategory = category;
        });
      },
      child: Container(
        width: 110,
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withOpacity(0.2)
              : (isDark ? const Color(0xFF1E1F2E).withOpacity(0.5) : Colors.white),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? color
                : (isDark ? Colors.white.withOpacity(0.04) : Colors.black.withOpacity(0.04)),
            width: 1.5,
          ),
          boxShadow: isDark
              ? []
              : [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.02),
                    blurRadius: 6,
                    offset: const Offset(0, 3),
                  )
                ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 6),
            Text(
              title,
              style: GoogleFonts.outfit(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar(bool isDark, int count) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            "$count items",
            style: GoogleFonts.outfit(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white60 : Colors.black54,
            ),
          ),
          IconButton(
            icon: Icon(
              _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
              size: 20,
              color: isDark ? Colors.white60 : Colors.black54,
            ),
            onPressed: () {
              setState(() {
                _isGridView = !_isGridView;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _buildFilesList(bool isDark, List<File> files) {
    if (_isGridView) {
      return GridView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        physics: const BouncingScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 0.85,
        ),
        itemCount: files.length,
        itemBuilder: (context, index) {
          final file = files[index];
          return _buildGridItem(isDark, file);
        },
      );
    } else {
      return ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        physics: const BouncingScrollPhysics(),
        itemCount: files.length,
        separatorBuilder: (context, index) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final file = files[index];
          return _buildListItem(isDark, file);
        },
      );
    }
  }

  Widget _buildGridItem(bool isDark, File file) {
    final path = file.path;
    final isVideo = _videos.contains(file);
    final isAudio = _audios.contains(file);
    final isImage = _images.contains(file);
    final filename = path.split('/').last;

    return GestureDetector(
      onTap: () => _openFile(file, isVideo, isAudio, isImage),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1F2E).withOpacity(0.4) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? Colors.white.withOpacity(0.04) : Colors.black.withOpacity(0.05),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Center(
                  child: _buildThumbnailPreview(file, isVideo, isAudio, isImage, isDark),
                ),
              ),
              const SizedBox(height: 6),
              Column(
                children: [
                  Text(
                    filename,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _getFileSizeString(file),
                        style: TextStyle(
                          fontSize: 10,
                          color: isDark ? Colors.white30 : Colors.black38,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _showFileOptions(file, isVideo, isAudio, isImage),
                        child: Icon(
                          Icons.more_horiz_rounded,
                          size: 14,
                          color: isDark ? Colors.white30 : Colors.black38,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildListItem(bool isDark, File file) {
    final path = file.path;
    final isVideo = _videos.contains(file);
    final isAudio = _audios.contains(file);
    final isImage = _images.contains(file);
    final filename = path.split('/').last;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      tileColor: isDark ? const Color(0xFF1E1F2E).withOpacity(0.4) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? Colors.white.withOpacity(0.04) : Colors.black.withOpacity(0.04),
        ),
      ),
      leading: SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: _buildThumbnailPreview(file, isVideo, isAudio, isImage, isDark),
        ),
      ),
      title: Text(
        filename,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.outfit(
          color: isDark ? Colors.white : Colors.black87,
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
      subtitle: Text(
        _getFileSizeString(file),
        style: TextStyle(
          color: isDark ? Colors.white30 : Colors.black38,
          fontSize: 11,
        ),
      ),
      trailing: IconButton(
        icon: Icon(Icons.more_vert_rounded, color: isDark ? Colors.white30 : Colors.black38, size: 20),
        onPressed: () => _showFileOptions(file, isVideo, isAudio, isImage),
      ),
      onTap: () => _openFile(file, isVideo, isAudio, isImage),
    );
  }

  Widget _buildThumbnailPreview(
      File file, bool isVideo, bool isAudio, bool isImage, bool isDark) {
    if (isImage) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.file(
          file,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (context, error, stackTrace) =>
              Icon(Icons.broken_image_rounded, color: Colors.orange.shade300, size: 30),
        ),
      );
    } else if (isVideo) {
      return Container(
        decoration: BoxDecoration(
          color: const Color(0xFF00D2FF).withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        width: 48,
        height: 48,
        child: const Icon(Icons.play_arrow_rounded, color: Color(0xFF00D2FF), size: 24),
      );
    } else {
      return Container(
        decoration: BoxDecoration(
          color: const Color(0xFFFF007A).withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        width: 48,
        height: 48,
        child: const Icon(Icons.music_note_rounded, color: Color(0xFFFF007A), size: 24),
      );
    }
  }

  String _getFileSizeString(File file) {
    try {
      final bytes = file.lengthSync();
      if (bytes > 1024 * 1024 * 1024) {
        return "${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB";
      } else {
        return "${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB";
      }
    } catch (_) {
      return "0 KB";
    }
  }

  void _openFile(File file, bool isVideo, bool isAudio, bool isImage) {
    if (isVideo || isAudio) {
      widget.onPlayStream(file.path);
    } else if (isImage) {
      widget.onViewImage(file.path);
    }
  }

  void _showFileOptions(File file, bool isVideo, bool isAudio, bool isImage) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filename = file.path.split('/').last;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF13141F) : Colors.white,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(28),
              topRight: Radius.circular(28),
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                filename,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.share_rounded, color: Color(0xFF6C63FF)),
                title: Text("Share", style: GoogleFonts.outfit(fontSize: 15)),
                onTap: () {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text("Sharing file: $filename")),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_rounded, color: Colors.redAccent),
                title: Text("Delete File", style: GoogleFonts.outfit(fontSize: 15, color: Colors.redAccent)),
                onTap: () async {
                  Navigator.pop(context);
                  try {
                    await file.delete();
                    _scanMedia();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text("Deleted $filename")),
                    );
                  } catch (e) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text("Failed to delete file: $e")),
                    );
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _showImportDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF13141F)
            : Colors.white,
        title: Text("Import media", style: GoogleFonts.outfit(fontWeight: FontWeight.bold)),
        content: Text(
          "To add test media files, place video, audio, or image files inside standard directories on your device (e.g. Download, Movies, Music, Pictures), then tap Sync.",
          style: GoogleFonts.outfit(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text("Close", style: GoogleFonts.outfit(color: const Color(0xFF6C63FF))),
          )
        ],
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.folder_open_rounded,
            size: 80,
            color: isDark ? Colors.white24 : Colors.black12,
          ),
          const SizedBox(height: 16),
          Text(
            "No files detected",
            style: GoogleFonts.outfit(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white30 : Colors.black38,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            "Put some video, audio, or image files in\nyour media folders and tap Sync",
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 13,
              color: isDark ? Colors.white24 : Colors.black38,
            ),
          ),
        ],
      ),
    );
  }
}
