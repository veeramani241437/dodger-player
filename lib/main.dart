import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dodger/features/browser/presentation/widgets/browser_viewport.dart';
import 'package:dodger/features/player/presentation/widgets/gesture_player.dart';
import 'package:dodger/features/player/presentation/widgets/image_viewer.dart';
import 'package:dodger/features/file_manager/presentation/file_manager_viewport.dart';
import 'package:dodger/features/settings/presentation/settings_viewport.dart';



void main() async {
  WidgetsFlutterBinding.ensureInitialized();



  runApp(const DodgerApp());
}

class DodgerApp extends StatefulWidget {
  const DodgerApp({super.key});

  @override
  State<DodgerApp> createState() => _DodgerAppState();

  static _DodgerAppState? of(BuildContext context) =>
      context.findAncestorStateOfType<_DodgerAppState>();
}

class _DodgerAppState extends State<DodgerApp> {
  ThemeMode _themeMode = ThemeMode.dark;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final isDark = prefs.getBool("is_dark_mode") ?? true;
    setState(() {
      _themeMode = isDark ? ThemeMode.dark : ThemeMode.light;
    });
  }

  void toggleTheme(bool isDark) {
    setState(() {
      _themeMode = isDark ? ThemeMode.dark : ThemeMode.light;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Premium theme systems modeled after Readdle Documents
    final lightTheme = ThemeData.light().copyWith(
      scaffoldBackgroundColor: const Color(0xFFF4F5F8),
      primaryColor: const Color(0xFF1E60FF), // Readdle iOS blue
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF1E60FF),
        secondary: Color(0xFF007AFF),
        surface: Colors.white,
        background: Color(0xFFF4F5F8),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: Colors.black87),
        titleTextStyle: TextStyle(color: Colors.black87, fontSize: 20, fontWeight: FontWeight.bold),
      ),
      textTheme: GoogleFonts.outfitTextTheme(ThemeData.light().textTheme),
    );

    final darkTheme = ThemeData.dark().copyWith(
      scaffoldBackgroundColor: const Color(0xFF0D0E15),
      primaryColor: const Color(0xFF6C63FF),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFF6C63FF),
        secondary: Color(0xFF00D2FF),
        surface: Color(0xFF1E1F2E),
        background: Color(0xFF0D0E15),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: Colors.white),
        titleTextStyle: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
      ),
      textTheme: GoogleFonts.outfitTextTheme(ThemeData.dark().textTheme),
    );

    return MaterialApp(
      title: 'Dodger Player',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: _themeMode,
      home: const DashboardShell(),
    );
  }
}

class DashboardShell extends StatefulWidget {
  const DashboardShell({super.key});

  @override
  State<DashboardShell> createState() => _DashboardShellState();
}

class _DashboardShellState extends State<DashboardShell> {
  int _currentIndex = 0;
  String _activeMediaStreamUrl = "";
  bool _showPlayerOverlay = false;
  String? _activeImageFilePath;

  void _playStream(String url) {
    setState(() {
      _activeMediaStreamUrl = url;
      _showPlayerOverlay = true;
    });
  }

  void _viewImage(String path) {
    setState(() {
      _activeImageFilePath = path;
    });
  }

  void _onSettingsChanged() {
    // Notify the root DodgerApp state to reload preferences/theme settings
    DodgerApp.of(context)?._loadTheme();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final List<Widget> tabs = [
      FileManagerViewport(
        onPlayStream: _playStream,
        onViewImage: _viewImage,
      ),
      BrowserViewport(
        onPlayStream: _playStream,
        isActive: _currentIndex == 1,
      ),
      SettingsViewport(onSettingsChanged: _onSettingsChanged),
    ];

    return Scaffold(
      body: Stack(
        children: [
          // Background decoration
          Positioned.fill(
            child: Container(
              color: isDark ? const Color(0xFF0D0E15) : const Color(0xFFF4F5F8),
            ),
          ),
          
          // Main Active Tab Content
          SafeArea(
            bottom: false,
            child: IndexedStack(
              index: _currentIndex,
              children: tabs,
            ),
          ),

          // Floating/Immersive Player Overlay layer (Audio/Video Player)
          if (_showPlayerOverlay && _activeMediaStreamUrl.isNotEmpty)
            GesturePlayer(
              mediaUrl: _activeMediaStreamUrl,
              onClose: () {
                setState(() {
                  _showPlayerOverlay = false;
                  _activeMediaStreamUrl = "";
                });
              },
            ),

          // Immersive Image Viewer layer
          if (_activeImageFilePath != null)
            ImageViewer(
              file: File(_activeImageFilePath!),
              onClose: () {
                setState(() {
                  _activeImageFilePath = null;
                });
              },
            ),
        ],
      ),
      bottomNavigationBar: _buildGlassNavigationBar(isDark),
    );
  }

  Widget _buildGlassNavigationBar(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0D0E15).withOpacity(0.85) : Colors.white.withOpacity(0.9),
        border: Border(
          top: BorderSide(
            color: isDark ? Colors.white.withOpacity(0.06) : Colors.black.withOpacity(0.05),
            width: 1,
          ),
        ),
      ),
      child: ClipRRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: BottomNavigationBar(
              currentIndex: _currentIndex,
              onTap: (index) {
                setState(() {
                  _currentIndex = index;
                });
              },
              backgroundColor: Colors.transparent,
              elevation: 0,
              selectedItemColor: isDark ? const Color(0xFF6C63FF) : const Color(0xFF1E60FF),
              unselectedItemColor: isDark ? Colors.white.withOpacity(0.35) : Colors.black.withOpacity(0.35),
              showSelectedLabels: true,
              showUnselectedLabels: true,
              type: BottomNavigationBarType.fixed,
              selectedLabelStyle: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 11),
              unselectedLabelStyle: GoogleFonts.outfit(fontWeight: FontWeight.w500, fontSize: 11),
              items: const [
                BottomNavigationBarItem(
                  icon: Icon(Icons.folder_copy_rounded),
                  label: 'My Files',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.language_rounded),
                  label: 'Browser',
                ),
                BottomNavigationBarItem(
                  icon: Icon(Icons.settings_rounded),
                  label: 'Settings',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
