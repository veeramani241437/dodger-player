import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dodger/core/services/ai_translation_service.dart';
import 'package:dodger/core/native/native_media_engine.dart';
import 'package:dodger/core/services/youtube_transcript_service.dart';

class BrowserViewport extends StatefulWidget {
  final Function(String) onPlayStream;
  final bool isActive;

  const BrowserViewport({
    super.key,
    required this.onPlayStream,
    required this.isActive,
  });

  @override
  State<BrowserViewport> createState() => _BrowserViewportState();
}

class _BrowserViewportState extends State<BrowserViewport> {
  final TextEditingController _urlController = TextEditingController(text: "https://www.youtube.com");
  InAppWebViewController? _webViewController;
  double _progress = 0;
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool _showInterceptButton = false;
  String _interceptableMediaUrl = "";
  String? _lastLoadedVideoId;

  // Live subtitles state
  String _currentSubtitle = "";
  StreamSubscription<String>? _subtitleSubscription;
  StreamSubscription<double>? _volumeSubscription;

  @override
  void initState() {
    super.initState();
    
    // Subscribe to translated subtitles to render overlay text on browser tab
    _subtitleSubscription = AITranslationService().subtitleStream.listen((text) {
      if (mounted) {
        setState(() {
          _currentSubtitle = text;
        });
      }
    });

    // Subscribe to volume ducking triggers to mute/duck the webview video volume
    _volumeSubscription = NativeMediaEngine().volumeStream.listen((volume) {
      _duckWebViewVideoVolume(volume);
    });
  }

  @override
  void didUpdateWidget(covariant BrowserViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isActive && oldWidget.isActive) {
      _pauseWebViewVideo();
      AITranslationService().stopTranslation();
      AITranslationService().stopAmbientMicTranslation();
    }
  }

  Future<void> _pauseWebViewVideo() async {
    try {
      await _webViewController?.evaluateJavascript(source: """
        (function() {
          let video = document.querySelector('video');
          if (video) {
            video.pause();
          }
        })();
      """);
    } catch (e) {
      print("[Browser Viewport] Error pausing WebView video: $e");
    }
  }

  @override
  void dispose() {
    _subtitleSubscription?.cancel();
    _volumeSubscription?.cancel();
    AITranslationService().stopTranslation();
    super.dispose();
  }

  Future<void> _duckWebViewVideoVolume(double volume) async {
    try {
      await _webViewController?.evaluateJavascript(source: """
        (function() {
          let video = document.querySelector('video');
          if (video) {
            video.volume = $volume;
          }
        })();
      """);
    } catch (e) {
      print("[Browser Viewport] Error ducking webview volume: $e");
    }
  }

  void _injectDOMTrackers() {
    _webViewController?.evaluateJavascript(source: """
      (function() {
        // 1. Setup Video Listeners
        function setupVideoListener() {
          let video = document.querySelector('video');
          if (video && !video.hasTranslationListener) {
            video.hasTranslationListener = true;
            console.log("[Dodger JS] HTML5 Video detected. Injecting listeners.");
            
            let lastSentTime = 0;
            video.addEventListener('timeupdate', () => {
              let now = Date.now();
              if (now - lastSentTime >= 300) {
                lastSentTime = now;
                window.flutter_inappwebview.callHandler('onTimeUpdate', Math.floor(video.currentTime * 1000));
              }
            });
            
            video.addEventListener('play', () => {
              window.flutter_inappwebview.callHandler('onPlayState', true);
            });
            
            video.addEventListener('pause', () => {
              window.flutter_inappwebview.callHandler('onPlayState', false);
            });
          }
        }

        setupVideoListener();
        if (!window.hasDodgerInterval) {
          window.hasDodgerInterval = true;
          setInterval(setupVideoListener, 1000);
        }

        // 2. Setup Subtitle DOM Observer
        if (!window.hasDodgerSubtitleObserver) {
          window.hasDodgerSubtitleObserver = true;
          console.log("[Dodger JS] Initializing DOM Subtitle Observer...");
          
          let lastText = "";
          
          function getSubtitleText() {
            // YouTube captions
            let ytSegment = document.querySelector('.ytp-caption-segment');
            if (ytSegment) {
              let segments = document.querySelectorAll('.ytp-caption-segment');
              return Array.from(segments).map(el => el.innerText).join(" ");
            }
            
            // Shaka Player (Hotstar, etc.)
            let shakaSpan = document.querySelector('.shaka-text-container span');
            if (shakaSpan) {
              let spans = document.querySelectorAll('.shaka-text-container span');
              return Array.from(spans).map(el => el.innerText).join(" ");
            }

            // Amazon Prime Video Subtitles
            let primeText = document.querySelector('.atvwebplayersdk-subtitle-text');
            if (primeText) {
              let lines = document.querySelectorAll('.atvwebplayersdk-subtitle-text');
              return Array.from(lines).map(el => el.innerText).join(" ");
            }
            
            // General HTML5 subtitle
            let generalSub = document.querySelector('[class*=\"subtitle\" i], [class*=\"caption\" i], [id*=\"subtitle\" i], [id*=\"caption\" i]');
            if (generalSub) {
              let text = generalSub.innerText || "";
              if (text.length > 0 && text.length < 150 && !generalSub.querySelector('video') && !generalSub.querySelector('iframe')) {
                return text;
              }
            }
            
            return "";
          }

          setInterval(function() {
            let currentText = getSubtitleText().trim();
            if (currentText && currentText !== lastText) {
              lastText = currentText;
              window.flutter_inappwebview.callHandler('onDOMSubtitleDetected', currentText);
            }
          }, 500);
        }
      })();
    """);
  }

  Future<void> _handleUrlTransition(String urlStr) async {
    final videoId = YouTubeTranscriptService.extractVideoId(urlStr);
    
    // Check if the video ID actually changed
    if (videoId != null && videoId != _lastLoadedVideoId) {
      _lastLoadedVideoId = videoId;
      print("[Browser Viewport] Client-side navigation detected new YouTube Video ID: $videoId");
      AITranslationService().stopTranslation();
      
      // Load user preferences dynamically
      final prefs = await SharedPreferences.getInstance();
      final targetLang = prefs.getString("target_language") ?? "ta";
      final apiKey = prefs.getString("gemini_api_key") ?? "";
      
      AITranslationService().startTranslation(targetLanguage: targetLang, apiKey: apiKey);
      AITranslationService().prepareTranslation(urlStr, true, youtubeVideoId: videoId);
      
      // Inject listeners to track playhead and DOM subtitles
      _injectDOMTrackers();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0D0E15) : const Color(0xFFF4F5F8),
      body: Column(
        children: [
          _buildAddressBar(isDark),
          if (_progress < 1.0)
            LinearProgressIndicator(
              value: _progress,
              backgroundColor: Colors.transparent,
              color: const Color(0xFF6C63FF),
              minHeight: 2,
            ),
          Expanded(
            child: Stack(
              children: [
                InAppWebView(
                  initialUrlRequest: URLRequest(
                    url: WebUri("https://www.youtube.com"),
                  ),
                  initialSettings: InAppWebViewSettings(
                    mediaPlaybackRequiresUserGesture: false,
                    allowsInlineMediaPlayback: true,
                    useShouldOverrideUrlLoading: true,
                    javaScriptEnabled: true,
                    domStorageEnabled: true,
                    databaseEnabled: true,
                    mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
                    cacheEnabled: true,
                  ),
                  onWebViewCreated: (controller) {
                    _webViewController = controller;
                    
                    // Add callbacks to receive playback position updates from javascript
                    controller.addJavaScriptHandler(
                      handlerName: 'onTimeUpdate',
                      callback: (args) {
                        if (args.isNotEmpty && args[0] is num) {
                          final int posMs = (args[0] as num).toInt();
                          AITranslationService().updatePlaybackPosition(posMs);
                        }
                      },
                    );

                    controller.addJavaScriptHandler(
                      handlerName: 'onPlayState',
                      callback: (args) async {
                        if (args.isNotEmpty && args[0] is bool) {
                          final bool isPlaying = args[0] as bool;
                          if (isPlaying) {
                            // Ensure translation service starts if paused
                            final url = _urlController.text;
                            final videoId = YouTubeTranscriptService.extractVideoId(url);
                            if (videoId != null) {
                              final prefs = await SharedPreferences.getInstance();
                              final targetLang = prefs.getString("target_language") ?? "ta";
                              final apiKey = prefs.getString("gemini_api_key") ?? "";
                              
                              AITranslationService().startTranslation(targetLanguage: targetLang, apiKey: apiKey);
                              AITranslationService().prepareTranslation(url, true, youtubeVideoId: videoId);
                            }
                          }
                        }
                      },
                    );

                    // Add callback to receive DOM subtitle scraping events
                    controller.addJavaScriptHandler(
                      handlerName: 'onDOMSubtitleDetected',
                      callback: (args) {
                        if (args.isNotEmpty && args[0] is String) {
                          final String subText = args[0] as String;
                          print("[Browser Viewport] DOM Subtitle detected: $subText");
                          AITranslationService().translateAndSpeakDOMSubtitle(subText);
                        }
                      },
                    );
                  },
                  onLoadStart: (controller, url) {
                    if (url != null) {
                      setState(() {
                        _urlController.text = url.toString();
                      });
                      AITranslationService().stopTranslation(); // Stop previous translations
                    }
                  },
                  onLoadStop: (controller, url) async {
                    if (url != null) {
                      final urlStr = url.toString();
                      setState(() {
                        _urlController.text = urlStr;
                      });
                      _checkForInterceptableMedia(urlStr);
                      
                      // Inject JavaScript trackers
                      _injectDOMTrackers();
                      
                      // Handle initial load URL checking
                      await _handleUrlTransition(urlStr);
                    }
                    final back = await controller.canGoBack();
                    final forward = await controller.canGoForward();
                    setState(() {
                      _canGoBack = back;
                      _canGoForward = forward;
                    });
                  },
                  onUpdateVisitedHistory: (controller, url, isReload) async {
                    if (url != null) {
                      final urlStr = url.toString();
                      setState(() {
                        _urlController.text = urlStr;
                      });
                      _checkForInterceptableMedia(urlStr);
                      
                      // Re-inject trackers on client-side routing change
                      _injectDOMTrackers();
                      
                      // Handle client-side history navigation
                      await _handleUrlTransition(urlStr);
                    }
                  },
                  onProgressChanged: (controller, progress) {
                    setState(() {
                      _progress = progress / 100;
                    });
                  },
                  shouldOverrideUrlLoading: (controller, navigationAction) async {
                    final uri = navigationAction.request.url;
                    if (uri != null) {
                      final urlStr = uri.toString();
                      if (urlStr.endsWith(".mp4") || urlStr.endsWith(".mkv") || urlStr.endsWith(".m3u8")) {
                        widget.onPlayStream(urlStr);
                        return NavigationActionPolicy.CANCEL;
                      }
                    }
                    return NavigationActionPolicy.ALLOW;
                  },
                ),

                // Browser Subtitle Overlay Banner
                if (_currentSubtitle.isNotEmpty)
                  Positioned(
                    bottom: 100,
                    left: 20,
                    right: 20,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.85),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFF00D2FF).withOpacity(0.2),
                          ),
                        ),
                        child: Text(
                          _currentSubtitle,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.outfit(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF00D2FF),
                            height: 1.3,
                          ),
                        ),
                      ),
                    ),
                  ),

                // Interception button overlay
                if (_showInterceptButton)
                  Positioned(
                    bottom: 24,
                    right: 24,
                    child: FloatingActionButton.extended(
                      onPressed: () {
                        _pauseWebViewVideo();
                        AITranslationService().stopTranslation();
                        widget.onPlayStream(_interceptableMediaUrl);
                      },
                      backgroundColor: const Color(0xFF6C63FF),
                      icon: const Icon(Icons.psychology_outlined, color: Colors.white),
                      label: const Text(
                        "Play in Dodger Engine (AI Translate)",
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddressBar(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1F2E).withOpacity(0.95) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? Colors.white.withOpacity(0.08) : Colors.black.withOpacity(0.05),
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.arrow_back_ios_new_rounded, 
              size: 18, 
              color: _canGoBack ? (isDark ? Colors.white : Colors.black87) : Colors.white.withOpacity(0.3)
            ),
            onPressed: _canGoBack ? () => _webViewController?.goBack() : null,
          ),
          IconButton(
            icon: Icon(Icons.arrow_forward_ios_rounded, 
              size: 18, 
              color: _canGoForward ? (isDark ? Colors.white : Colors.black87) : Colors.white.withOpacity(0.3)
            ),
            onPressed: _canGoForward ? () => _webViewController?.goForward() : null,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Container(
              height: 42,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0D0E15) : const Color(0xFFEFEFF4),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? Colors.white.withOpacity(0.05) : Colors.black.withOpacity(0.05),
                ),
              ),
              child: Center(
                child: TextField(
                  controller: _urlController,
                  style: TextStyle(fontSize: 13, color: isDark ? Colors.white : Colors.black87),
                  textAlignVertical: TextAlignVertical.center,
                  decoration: InputDecoration(
                    hintText: "Search or enter web URL",
                    hintStyle: TextStyle(color: isDark ? Colors.white24 : Colors.black38, fontSize: 12),
                    prefixIcon: const Icon(Icons.lock_rounded, size: 14, color: Colors.greenAccent),
                    prefixIconConstraints: const BoxConstraints(minWidth: 32),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onSubmitted: (val) {
                    var targetUrl = val;
                    if (!targetUrl.startsWith("http://") && !targetUrl.startsWith("https://")) {
                      targetUrl = "https://www.google.com/search?q=$targetUrl";
                    }
                    _webViewController?.loadUrl(
                      urlRequest: URLRequest(url: WebUri(targetUrl)),
                    );
                  },
                ),
              ),
            ),
          ),
          IconButton(
            icon: Icon(Icons.refresh_rounded, size: 20, color: isDark ? Colors.white : Colors.black87),
            onPressed: () => _webViewController?.reload(),
          ),
          IconButton(
            icon: Icon(
              Icons.psychology_outlined,
              size: 22,
              color: AITranslationService().isTranslationActive || AITranslationService().isMicTranslationActive
                  ? const Color(0xFF00D2FF)
                  : (isDark ? Colors.white70 : Colors.black54),
            ),
            onPressed: () => _showWebTranslateSheet(context),
          ),
        ],
      ),
    );
  }

  void _showWebTranslateSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final isTranslationOn = AITranslationService().isTranslationActive;
            final isMicTranslationOn = AITranslationService().isMicTranslationActive;
            
            return Container(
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
                        "AI Web Translation Settings",
                        style: GoogleFonts.outfit(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white54),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    "Dub external streaming video sites like Hotstar, Prime, YouTube, or Netflix in Tamil in real-time.",
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withOpacity(0.5),
                    ),
                  ),
                  const Divider(color: Colors.white12, height: 32),
                  
                  // Mode 1: Subtitle observer translation
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      "Option A: Translate DOM Subtitles",
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: const Text(
                      "Extracts on-screen captions from the website and speaks the translated overlay",
                      style: TextStyle(color: Colors.white30, fontSize: 12),
                    ),
                    trailing: Switch(
                      value: isTranslationOn,
                      activeColor: const Color(0xFF00D2FF),
                      onChanged: (val) async {
                        final prefs = await SharedPreferences.getInstance();
                        final targetLang = prefs.getString("target_language") ?? "ta";
                        final apiKey = prefs.getString("gemini_api_key") ?? "";

                        if (val) {
                          AITranslationService().stopAmbientMicTranslation();
                          AITranslationService().startTranslation(targetLanguage: targetLang, apiKey: apiKey);
                          AITranslationService().prepareTranslation(_urlController.text, true);
                          _injectDOMTrackers();
                        } else {
                          AITranslationService().stopTranslation();
                        }
                        
                        setSheetState(() {});
                        setState(() {});
                      },
                    ),
                  ),
                  
                  const Divider(color: Colors.white12, height: 24),
                  
                  // Mode 2: Ambient Mic Dubbing
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      "Option B: Ambient Mic Dubbing",
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: const Text(
                      "Translates speaker audio directly using microphone ASR (Best for videos with no captions)",
                      style: TextStyle(color: Colors.white30, fontSize: 12),
                    ),
                    trailing: Switch(
                      value: isMicTranslationOn,
                      activeColor: const Color(0xFF00D2FF),
                      onChanged: (val) async {
                        final prefs = await SharedPreferences.getInstance();
                        final targetLang = prefs.getString("target_language") ?? "ta";
                        final apiKey = prefs.getString("gemini_api_key") ?? "";

                        if (val) {
                          AITranslationService().stopTranslation();
                          await AITranslationService().startAmbientMicTranslation(
                            targetLanguage: targetLang,
                            apiKey: apiKey,
                          );
                        } else {
                          AITranslationService().stopAmbientMicTranslation();
                        }
                        
                        setSheetState(() {});
                        setState(() {});
                      },
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _checkForInterceptableMedia(String url) {
    if (url.contains("youtube.com/watch") || url.contains("vimeo.com/") || url.contains("twitch.tv/")) {
      setState(() {
        _showInterceptButton = true;
        _interceptableMediaUrl = url;
      });
    } else {
      setState(() {
        _showInterceptButton = false;
        _interceptableMediaUrl = "";
      });
    }
  }
}
