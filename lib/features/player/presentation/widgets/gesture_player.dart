import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:dodger/core/native/native_media_engine.dart';
import 'package:dodger/core/services/ai_translation_service.dart';
import 'package:dodger/core/services/youtube_transcript_service.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

class GesturePlayer extends StatefulWidget {
  final String mediaUrl;
  final VoidCallback onClose;

  const GesturePlayer({
    super.key,
    required this.mediaUrl,
    required this.onClose,
  });

  @override
  State<GesturePlayer> createState() => _GesturePlayerState();
}

class _GesturePlayerState extends State<GesturePlayer> {
  final NativeMediaEngine _mediaEngine = NativeMediaEngine();
  final AITranslationService _aiService = AITranslationService();

  VideoPlayerController? _videoController;
  bool _isVideoInitialized = false;
  bool _isPlaying = false;
  double _volume = 1.0;
  double _brightness = 0.5;
  int _positionMs = 0;
  int _durationMs = 1; // Default fallback to prevent division by zero
  String _currentSubtitle = "";

  // Translation settings state
  bool _isTranslateOn = false;
  String _selectedLanguage = "ta"; // Default to Tamil as requested
  final TextEditingController _apiKeyController = TextEditingController();

  StreamSubscription<double>? _volumeSubscription;
  StreamSubscription<String>? _subtitleSubscription;

  @override
  void initState() {
    super.initState();
    _loadSettingsAndInit();
    
    // Subscribe to AI translation subtitle streams to render live captions
    _subtitleSubscription = _aiService.subtitleStream.listen((text) {
      if (mounted) {
        setState(() {
          _currentSubtitle = text;
        });
      }
    });

    // Subscribe to volume ducking triggers from Native FFI Core
    _volumeSubscription = _mediaEngine.volumeStream.listen((duckFactor) {
      if (mounted && _videoController != null) {
        // Apply the duck factor (e.g. 0.2 when AI speaks, 1.0 when it stops) to the user's volume
        _videoController!.setVolume(duckFactor * _volume);
      }
    });
  }

  Future<void> _loadSettingsAndInit() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _selectedLanguage = prefs.getString("target_language") ?? "ta";
      _apiKeyController.text = prefs.getString("gemini_api_key") ?? "";
      _isTranslateOn = prefs.getBool("is_translation_active") ?? true;
    });

    _initializePlayer();
  }

  Future<void> _initializePlayer() async {
    print("[GesturePlayer] Initializing media player for url: ${widget.mediaUrl}");
    
    try {
      // 1. Initialize Native FFI Engine to simulate/hook audio intercept
      _mediaEngine.initialize(widget.mediaUrl);
      _mediaEngine.play();
    } catch (e) {
      print("[GesturePlayer] Error initializing native media engine: $e");
    }

    final videoId = YouTubeTranscriptService.extractVideoId(widget.mediaUrl);

    try {
      // 2. Initialize translation service
      if (_isTranslateOn) {
        _aiService.startTranslation(
          targetLanguage: _selectedLanguage,
          apiKey: _apiKeyController.text,
        );
        _aiService.prepareTranslation(
          widget.mediaUrl,
          false,
          youtubeVideoId: videoId,
        );
      }
    } catch (e) {
      print("[GesturePlayer] Error initializing AI translation: $e");
    }

    try {
      String resolvedUrl = widget.mediaUrl;

      // Check if it is a YouTube watch URL and resolve to direct stream URL
      if (videoId != null) {
        print("[GesturePlayer] Resolving direct stream URL for YouTube video: $videoId");
        final ytClient = yt.YoutubeExplode();
        try {
          final manifest = await ytClient.videos.streams.getManifest(videoId);
          yt.MuxedStreamInfo? streamInfo;
          if (manifest.muxed.isNotEmpty) {
            streamInfo = manifest.muxed.first;
            for (var stream in manifest.muxed) {
              if (stream.size.totalBytes > streamInfo!.size.totalBytes) {
                streamInfo = stream;
              }
            }
          }
          if (streamInfo != null) {
            resolvedUrl = streamInfo.url.toString();
            print("[GesturePlayer] Resolved YouTube stream URL: $resolvedUrl");
          }
        } catch (e) {
          print("[GesturePlayer] Error extracting YouTube stream: $e");
        } finally {
          ytClient.close();
        }
      }

      // 3. Initialize the UI Video Player
      final isNetwork = resolvedUrl.startsWith("http://") || resolvedUrl.startsWith("https://");
      if (isNetwork) {
        _videoController = VideoPlayerController.networkUrl(
          Uri.parse(resolvedUrl),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
      } else {
        var cleanPath = resolvedUrl;
        if (cleanPath.startsWith("file://")) {
          cleanPath = cleanPath.substring(7);
        }
        _videoController = VideoPlayerController.file(
          File(cleanPath),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
      }

      int lastUpdatedMs = 0;
      // 4. Sync player position and update translation pipeline
      _videoController!.addListener(() {
        if (mounted) {
          if (_videoController!.value.hasError) {
            print("[GesturePlayer] Player error: ${_videoController!.value.errorDescription}");
          }
          if (_isVideoInitialized) {
            final currentPos = _videoController!.value.position.inMilliseconds;
            // Throttle UI rebuild and segment updates to once per 250ms
            if ((currentPos - lastUpdatedMs).abs() >= 250) {
              lastUpdatedMs = currentPos;
              setState(() {
                _positionMs = currentPos;
              });
              // Update the translation playhead
              _aiService.updatePlaybackPosition(currentPos);
            }
          }
        }
      });

      await _videoController!.initialize();
      print("[GesturePlayer] Video initialized successfully.");
      if (mounted) {
        setState(() {
          _isVideoInitialized = true;
          _isPlaying = true;
          _durationMs = _videoController!.value.duration.inMilliseconds;
        });
        _videoController!.play();
        _videoController!.setVolume(_volume);
      }
    } catch (e) {
      print("[GesturePlayer] Video initialization failed: $e");
    }
  }

  @override
  void dispose() {
    _mediaEngine.stop();
    _aiService.stopTranslation();
    _videoController?.dispose();
    _apiKeyController.dispose();
    _volumeSubscription?.cancel();
    _subtitleSubscription?.cancel();
    super.dispose();
  }

  void _togglePlayPause() {
    if (!_isVideoInitialized) return;

    if (_isPlaying) {
      _videoController!.pause();
      _mediaEngine.pause();
    } else {
      _videoController!.play();
      _mediaEngine.play();
    }
    setState(() {
      _isPlaying = !_isPlaying;
    });
  }

  void _handleVerticalDrag(DragUpdateDetails details, double screenWidth) {
    // Left half of screen controls brightness, Right half controls volume
    final isLeftHalf = details.localPosition.dx < (screenWidth / 2);
    final delta = details.delta.dy / 250; // Drag speed controller

    setState(() {
      if (isLeftHalf) {
        _brightness = (_brightness - delta).clamp(0.0, 1.0);
      } else {
        _volume = (_volume - delta).clamp(0.0, 1.0);
        _videoController?.setVolume(_volume);
      }
    });
  }

  void _handleHorizontalDrag(DragUpdateDetails details) {
    if (!_isVideoInitialized) return;

    // Seek +/- 5 seconds depending on swipe direction
    final delta = details.delta.dx > 0 ? 5000 : -5000;
    final newPos = (_positionMs + delta).clamp(0, _durationMs);
    
    _videoController!.seekTo(Duration(milliseconds: newPos));
    _mediaEngine.seekTo(newPos);
    setState(() {
      _positionMs = newPos;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isAudioOnly = widget.mediaUrl.endsWith(".mp3") || widget.mediaUrl.endsWith(".wav") || widget.mediaUrl.endsWith(".m4a");

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // 1. Real Video Renderer Viewport (centered with correct aspect ratio)
          Positioned.fill(
            child: Center(
              child: _isVideoInitialized && !isAudioOnly
                  ? AspectRatio(
                      aspectRatio: _videoController!.value.aspectRatio,
                      child: VideoPlayer(_videoController!),
                    )
                  : Container(
                      color: const Color(0xFF0F101A),
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              isAudioOnly ? Icons.music_note_rounded : Icons.play_circle_outline_rounded,
                              size: 84,
                              color: const Color(0xFF6C63FF).withOpacity(0.4),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              isAudioOnly ? "Playing Audio Track..." : "Loading Media Stream...",
                              style: const TextStyle(color: Colors.white30, fontSize: 15),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),

          // 2. Brightness filter overlay
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                color: Colors.black.withOpacity(1.0 - _brightness),
              ),
            ),
          ),

          // 3. Primary Swipe Gestures Overlay Detector
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (details) => _handleVerticalDrag(details, size.width),
              onHorizontalDragUpdate: _handleHorizontalDrag,
              onTap: _togglePlayPause,
              child: Container(
                color: Colors.transparent,
              ),
            ),
          ),

          // 4. Subtitles rendering overlay
          if (_currentSubtitle.isNotEmpty)
            Positioned(
              bottom: 130,
              left: 24,
              right: 24,
              child: Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.75),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFF00D2FF).withOpacity(0.2),
                        ),
                      ),
                      child: Text(
                        _currentSubtitle,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.outfit(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF00D2FF),
                          height: 1.3,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 5. Volume/Brightness visual feedback indicator overlays
          _buildStatusIndicators(size),

          // 6. Navigation Control Top Bar
          Positioned(
            top: 40,
            left: 16,
            right: 16,
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
                  onPressed: widget.onClose,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.mediaUrl.split('/').last,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      fontSize: 15,
                      color: Colors.white.withOpacity(0.9),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 7. Timeline slider and AI translation triggers (Bottom strip)
          Positioned(
            bottom: 40,
            left: 20,
            right: 20,
            child: Column(
              children: [
                Row(
                  children: [
                    Text(
                      _formatDuration(_positionMs),
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                    const SizedBox(width: 6),
                    const Text("/", style: TextStyle(color: Colors.white24, fontSize: 11)),
                    const SizedBox(width: 6),
                    Text(
                      _formatDuration(_durationMs),
                      style: const TextStyle(color: Colors.white30, fontSize: 11),
                    ),
                    const Spacer(),
                    
                    // Floating Brain Translation settings panel trigger
                    FloatingActionButton.small(
                      heroTag: "ai_translate_button",
                      onPressed: () => _showTranslateSheet(context),
                      backgroundColor: _isTranslateOn 
                          ? const Color(0xFF00D2FF) 
                          : const Color(0xFF6C63FF),
                      child: const Icon(
                        Icons.psychology_outlined,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                
                // Interactive timeline seeker slider
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    thumbColor: _isTranslateOn ? const Color(0xFF00D2FF) : const Color(0xFF6C63FF),
                    activeTrackColor: _isTranslateOn ? const Color(0xFF00D2FF) : const Color(0xFF6C63FF),
                    inactiveTrackColor: Colors.white12,
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                  ),
                  child: Slider(
                    value: _positionMs.toDouble().clamp(0.0, _durationMs.toDouble()),
                    min: 0.0,
                    max: _durationMs.toDouble(),
                    onChanged: (val) {
                      if (_isVideoInitialized) {
                        final seekTarget = Duration(milliseconds: val.toInt());
                        _videoController!.seekTo(seekTarget);
                        _mediaEngine.seekTo(val.toInt());
                        setState(() {
                          _positionMs = val.toInt();
                        });
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusIndicators(Size size) {
    return Positioned(
      top: 100,
      left: 20,
      right: 20,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const Icon(Icons.lightbulb_outline_rounded, color: Colors.amberAccent, size: 16),
              const SizedBox(width: 6),
              Text(
                "${(_brightness * 100).toInt()}%",
                style: const TextStyle(color: Colors.amberAccent, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          Row(
            children: [
              const Icon(Icons.volume_up_rounded, color: Color(0xFF00D2FF), size: 16),
              const SizedBox(width: 6),
              Text(
                "${(_volume * 100).toInt()}%",
                style: const TextStyle(color: Color(0xFF00D2FF), fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showTranslateSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Container(
                decoration: const BoxDecoration(
                  color: Color(0xFF13141F),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(28),
                    topRight: Radius.circular(28),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          "AI Live Translate Settings",
                          style: GoogleFonts.outfit(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        Switch(
                          value: _isTranslateOn,
                          activeColor: const Color(0xFF00D2FF),
                          onChanged: (val) async {
                            setSheetState(() {
                              _isTranslateOn = val;
                            });
                            setState(() {
                              _isTranslateOn = val;
                            });
                            
                            final prefs = await SharedPreferences.getInstance();
                            await prefs.setBool("is_translation_active", val);

                            if (_isTranslateOn) {
                              final videoId = YouTubeTranscriptService.extractVideoId(widget.mediaUrl);
                              _aiService.startTranslation(
                                targetLanguage: _selectedLanguage,
                                apiKey: _apiKeyController.text,
                              );
                              _aiService.prepareTranslation(
                                widget.mediaUrl,
                                false,
                                youtubeVideoId: videoId,
                              );
                            } else {
                              _aiService.stopTranslation();
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "Translate streaming or local audio tracks on-the-fly using Google Gemini and Microsoft Edge-TTS.",
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.white.withOpacity(0.5),
                      ),
                    ),
                    const Divider(color: Colors.white12, height: 32),
                    
                    const Text(
                      "Target Dubbing Language",
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D0E15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _selectedLanguage,
                          dropdownColor: const Color(0xFF0D0E15),
                          isExpanded: true,
                          style: const TextStyle(color: Colors.white),
                          items: const [
                            DropdownMenuItem(value: "ta", child: Text("Tamil (தமிழ்)")),
                            DropdownMenuItem(value: "es", child: Text("Spanish (Español)")),
                            DropdownMenuItem(value: "fr", child: Text("French (Français)")),
                            DropdownMenuItem(value: "de", child: Text("German (Deutsch)")),
                            DropdownMenuItem(value: "hi", child: Text("Hindi (हिन्दी)")),
                            DropdownMenuItem(value: "en", child: Text("English")),
                          ],
                          onChanged: (val) async {
                            if (val != null) {
                              setSheetState(() {
                                _selectedLanguage = val;
                              });
                              setState(() {
                                _selectedLanguage = val;
                              });

                              final prefs = await SharedPreferences.getInstance();
                              await prefs.setString("target_language", val);

                              if (_isTranslateOn) {
                                final videoId = YouTubeTranscriptService.extractVideoId(widget.mediaUrl);
                                _aiService.stopTranslation();
                                _aiService.startTranslation(
                                  targetLanguage: _selectedLanguage,
                                  apiKey: _apiKeyController.text,
                                );
                                _aiService.prepareTranslation(
                                  widget.mediaUrl,
                                  false,
                                  youtubeVideoId: videoId,
                                );
                              }
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    const Text(
                      "Gemini API Key (Optional Free Tier)",
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D0E15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: TextField(
                        controller: _apiKeyController,
                        obscureText: true,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: const InputDecoration(
                          hintText: "Enter AI API Key to run cloud models",
                          hintStyle: TextStyle(color: Colors.white30),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        ),
                        onSubmitted: (val) async {
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setString("gemini_api_key", val);
                          if (_isTranslateOn) {
                            _aiService.geminiApiKey = val;
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF6C63FF),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: () async {
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setString("gemini_api_key", _apiKeyController.text);
                          if (_isTranslateOn) {
                            _aiService.geminiApiKey = _apiKeyController.text;
                          }
                          Navigator.pop(context);
                        },
                        child: const Text(
                          "Save Settings",
                          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _formatDuration(int ms) {
    final dur = Duration(milliseconds: ms);
    final min = dur.inMinutes.toString().padLeft(2, '0');
    final sec = (dur.inSeconds % 60).toString().padLeft(2, '0');
    return "$min:$sec";
  }
}
