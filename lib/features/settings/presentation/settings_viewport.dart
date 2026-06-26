import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dodger/core/services/ai_translation_service.dart';
import 'package:dodger/core/services/audio_extractor_service.dart';

class SettingsViewport extends StatefulWidget {
  final VoidCallback onSettingsChanged;

  const SettingsViewport({super.key, required this.onSettingsChanged});

  @override
  State<SettingsViewport> createState() => _SettingsViewportState();
}

class _SettingsViewportState extends State<SettingsViewport> {
  final _apiKeyController = TextEditingController();
  String _selectedLanguage = "ta";
  bool _isDarkMode = true;
  double _duckingLevel = 0.2;
  String _appVersion = "1.0.0 (Build 1)";

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _apiKeyController.text = prefs.getString("gemini_api_key") ?? "";
      _selectedLanguage = prefs.getString("target_language") ?? "ta";
      _isDarkMode = prefs.getBool("is_dark_mode") ?? true;
      _duckingLevel = prefs.getDouble("ducking_level") ?? 0.2;
    });
  }

  Future<void> _saveSetting(String key, dynamic value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value is String) {
      await prefs.setString(key, value);
    } else if (value is bool) {
      await prefs.setBool(key, value);
    } else if (value is double) {
      await prefs.setDouble(key, value);
    }

    // Sync settings to active services
    if (key == "gemini_api_key") {
      AITranslationService().geminiApiKey = value;
    } else if (key == "target_language") {
      AITranslationService().stopTranslation();
      AITranslationService().startTranslation(
        targetLanguage: value,
        apiKey: _apiKeyController.text,
      );
    }

    widget.onSettingsChanged();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          "Settings",
          style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 24),
        ),
        elevation: 0,
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeader("App Theme"),
            _buildCard([
              SwitchListTile(
                title: Text(
                  "Dark Mode Theme",
                  style: GoogleFonts.outfit(fontWeight: FontWeight.w500, fontSize: 16),
                ),
                subtitle: Text(
                  "Toggle between dark charcoal and light layouts",
                  style: TextStyle(fontSize: 13, color: isDark ? Colors.white60 : Colors.black54),
                ),
                value: _isDarkMode,
                activeColor: const Color(0xFF6C63FF),
                onChanged: (val) {
                  setState(() {
                    _isDarkMode = val;
                  });
                  _saveSetting("is_dark_mode", val);
                },
              ),
            ]),
            const SizedBox(height: 24),
            _buildSectionHeader("Translation & Language Settings"),
            _buildCard([
              ListTile(
                title: Text(
                  "Default Target Language",
                  style: GoogleFonts.outfit(fontWeight: FontWeight.w500, fontSize: 16),
                ),
                subtitle: Text(
                  "Select the speech dubbing output language",
                  style: TextStyle(fontSize: 12, color: isDark ? Colors.white60 : Colors.black54),
                ),
                trailing: DropdownButton<String>(
                  value: _selectedLanguage,
                  dropdownColor: isDark ? const Color(0xFF1E1F2E) : Colors.white,
                  style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                  underline: const SizedBox(),
                  items: const [
                    DropdownMenuItem(value: "ta", child: Text("Tamil (தமிழ்)")),
                    DropdownMenuItem(value: "es", child: Text("Spanish (Español)")),
                    DropdownMenuItem(value: "fr", child: Text("French (Français)")),
                    DropdownMenuItem(value: "de", child: Text("German (Deutsch)")),
                    DropdownMenuItem(value: "hi", child: Text("Hindi (हिन्दी)")),
                    DropdownMenuItem(value: "en", child: Text("English")),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedLanguage = val;
                      });
                      _saveSetting("target_language", val);
                    }
                  },
                ),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16, color: Colors.white10),
              ListTile(
                title: Text(
                  "Original Audio Ducking",
                  style: GoogleFonts.outfit(fontWeight: FontWeight.w500, fontSize: 16),
                ),
                subtitle: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                  ),
                  child: Slider(
                    value: _duckingLevel,
                    min: 0.0,
                    max: 0.5,
                    divisions: 5,
                    activeColor: const Color(0xFF6C63FF),
                    onChanged: (val) {
                      setState(() {
                        _duckingLevel = val;
                      });
                      _saveSetting("ducking_level", val);
                    },
                  ),
                ),
                trailing: Text(
                  "${(_duckingLevel * 100).toInt()}% vol",
                  style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ]),
            const SizedBox(height: 24),
            _buildSectionHeader("AI Integrations (Free Tier)"),
            _buildCard([
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Google Gemini API Key",
                      style: GoogleFonts.outfit(fontWeight: FontWeight.w500, fontSize: 16),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "Needed to transcribe/translate files without captions. Get a free API key online.",
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.white60 : Colors.black54),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF0D0E15) : const Color(0xFFF1F2F5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: isDark ? Colors.white10 : Colors.black12),
                      ),
                      child: TextField(
                        controller: _apiKeyController,
                        obscureText: true,
                        style: GoogleFonts.outfit(
                          fontSize: 14,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                        decoration: InputDecoration(
                          hintText: "Enter Gemini API Key",
                          hintStyle: TextStyle(color: isDark ? Colors.white30 : Colors.black38),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.save_rounded, color: Color(0xFF6C63FF)),
                            onPressed: () {
                              _saveSetting("gemini_api_key", _apiKeyController.text);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text("Gemini API Key saved successfully.")),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 24),
            _buildSectionHeader("Storage Utilities"),
            _buildCard([
              ListTile(
                leading: const Icon(Icons.delete_sweep_rounded, color: Colors.redAccent),
                title: Text(
                  "Clear Cached WAV Tracks",
                  style: GoogleFonts.outfit(fontWeight: FontWeight.w500, fontSize: 16),
                ),
                subtitle: const Text("Delete temporary extracted audio tracks to save space", style: TextStyle(fontSize: 12)),
                onTap: () async {
                  await AudioExtractorService.clearCache();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text("WAV Audio cache cleared.")),
                  );
                },
              ),
            ]),
            const SizedBox(height: 36),
            Center(
              child: Column(
                children: [
                  Text(
                    "Dodger Player",
                    style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 16, color: isDark ? Colors.white30 : Colors.black38),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Version $_appVersion",
                    style: GoogleFonts.outfit(fontSize: 13, color: isDark ? Colors.white30 : Colors.black38),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: GoogleFonts.outfit(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: const Color(0xFF6C63FF),
          letterSpacing: 1.0,
        ),
      ),
    );
  }

  Widget _buildCard(List<Widget> children) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1F2E).withOpacity(0.6) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? Colors.white.withOpacity(0.05) : Colors.black.withOpacity(0.05),
        ),
        boxShadow: isDark
            ? []
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                )
              ],
      ),
      child: Column(
        children: children,
      ),
    );
  }
}
