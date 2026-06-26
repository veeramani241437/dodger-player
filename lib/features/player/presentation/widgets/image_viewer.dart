import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class ImageViewer extends StatelessWidget {
  final File file;
  final VoidCallback onClose;

  const ImageViewer({
    super.key,
    required this.file,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filename = file.path.split('/').last;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF4F5F8),
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: isDark ? Colors.white : Colors.black87, size: 20),
          onPressed: onClose,
        ),
        title: Text(
          filename,
          style: GoogleFonts.outfit(
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: isDark ? Colors.white : Colors.black87,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          IconButton(
            icon: Icon(Icons.share_rounded, color: isDark ? Colors.white : Colors.black87),
            onPressed: () {
              // Share functionality fallback
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text("Sharing file: $filename")),
              );
            },
          ),
        ],
      ),
      body: Center(
        child: Hero(
          tag: file.path,
          child: InteractiveViewer(
            panEnabled: true,
            boundaryMargin: const EdgeInsets.all(20),
            minScale: 0.5,
            maxScale: 4.0,
            child: Image.file(
              file,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) {
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.broken_image_rounded, size: 72, color: Colors.redAccent),
                    const SizedBox(height: 16),
                    Text(
                      "Failed to load image",
                      style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
