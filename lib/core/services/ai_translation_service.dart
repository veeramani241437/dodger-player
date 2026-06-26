import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:dodger/core/native/native_media_engine.dart';
import 'package:dodger/core/services/audio_extractor_service.dart';
import 'package:dodger/core/services/edge_tts_client.dart';
import 'package:dodger/core/services/youtube_transcript_service.dart';
import 'package:record/record.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:audio_session/audio_session.dart';

class TranslationSegment {
  final int startMs;
  final int endMs;
  final String text;
  bool isSynthesized = false;
  File? audioFile;
  bool isSpoken = false;

  TranslationSegment({
    required this.startMs,
    required this.endMs,
    required this.text,
  });

  @override
  String toString() => "[$startMs ms - $endMs ms]: $text";
}

class AITranslationService {
  static final AITranslationService _instance = AITranslationService._internal();
  factory AITranslationService() => _instance;

  final NativeMediaEngine _mediaEngine = NativeMediaEngine();
  final EdgeTTSClient _ttsClient = EdgeTTSClient();
  final AudioPlayer _ttsPlayer = AudioPlayer();

  // Streams for UI subtitles and ducking
  final StreamController<String> _subtitleController = StreamController<String>.broadcast();
  Stream<String> get subtitleStream => _subtitleController.stream;

  // Active status settings
  bool _isTranslationActive = false;
  bool get isTranslationActive => _isTranslationActive;

  // Ambient Mic translation status settings
  bool _isMicTranslationActive = false;
  bool get isMicTranslationActive => _isMicTranslationActive;

  AudioRecorder? _audioRecorder;
  Timer? _micSliceTimer;
  int _micSliceIndex = 0;

  String _targetLanguage = "ta"; // Default Tamil
  String? geminiApiKey;

  // Media parameters
  String _mediaPath = "";
  bool _isWeb = false;
  String? _youtubeVideoId;

  // Timeline segment state
  final List<TranslationSegment> _segments = [];
  final Set<int> _translatedWindows = {}; // translated 30-second blocks
  bool _isFetchingYouTubeTranscript = false;
  final Set<int> _synthesizingSegments = {}; // startMs keys for segments being synthesized

  AITranslationService._internal() {
    _initAudioSession();
    _initTtsPlayer();
  }

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playback,
        avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.mixWithOthers,
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.music,
          usage: AndroidAudioUsage.media,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gainTransientMayDuck,
      ));
      print("[AI Service] Audio session configured for mixing.");
    } catch (e) {
      print("[AI Service] Failed to configure audio session: $e");
    }
  }

  void _initTtsPlayer() {
    _ttsPlayer.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        // Restores main media volume when TTS speech completes
        _mediaEngine.restoreAudio();
      }
    });
  }

  /// Configures and starts the translation service
  void startTranslation({required String targetLanguage, String? apiKey}) {
    _isTranslationActive = true;
    _targetLanguage = targetLanguage;
    geminiApiKey = apiKey;
    print("[AI Service] Translation activated. Target: $_targetLanguage");
    
    // Trigger preparation if media is already loaded
    if (_mediaPath.isNotEmpty) {
      prepareTranslation(_mediaPath, _isWeb, youtubeVideoId: _youtubeVideoId);
    }
  }

  /// Stops the translation service and releases assets
  void stopTranslation() {
    _isTranslationActive = false;
    _isMicTranslationActive = false;
    _micSliceTimer?.cancel();
    _micSliceTimer = null;
    
    _audioRecorder?.stop().then((_) {
      _audioRecorder?.dispose();
      _audioRecorder = null;
    });

    _mediaEngine.restoreAudio();
    _ttsPlayer.stop();
    _subtitleController.add(""); // Clear subtitles
    _segments.clear();
    _translatedWindows.clear();
    _synthesizingSegments.clear();
    print("[AI Service] Translation deactivated.");
  }

  /// Starts Ambient Microphone Dubbing mode
  Future<void> startAmbientMicTranslation({required String targetLanguage, String? apiKey}) async {
    if (apiKey == null || apiKey.isEmpty) {
      print("[AI Service] Gemini API key required for Ambient Mic Mode.");
      return;
    }
    
    final micPermission = await Permission.microphone.request();
    if (!micPermission.isGranted) {
      print("[AI Service] Microphone permission not granted.");
      return;
    }

    _isMicTranslationActive = true;
    _targetLanguage = targetLanguage;
    geminiApiKey = apiKey;
    _micSliceIndex = 0;
    
    _audioRecorder = AudioRecorder();
    print("[AI Service] Starting Ambient Microphone Dubbing...");

    // Start buffer loop
    _startRecordingNextMicSlice();
  }

  /// Stops Ambient Microphone Dubbing mode
  void stopAmbientMicTranslation() {
    _isMicTranslationActive = false;
    _micSliceTimer?.cancel();
    _micSliceTimer = null;
    
    _audioRecorder?.stop().then((_) {
      _audioRecorder?.dispose();
      _audioRecorder = null;
    });

    _mediaEngine.restoreAudio();
    _ttsPlayer.stop();
    _subtitleController.add(""); // Clear subtitles
    print("[AI Service] Ambient Microphone Dubbing stopped.");
  }

  Future<void> _startRecordingNextMicSlice() async {
    if (!_isMicTranslationActive) return;

    try {
      final tempDir = await getTemporaryDirectory();
      final fileIndex = _micSliceIndex % 2;
      final filePath = "${tempDir.path}/ambient_mic_$fileIndex.wav";
      _micSliceIndex++;

      String? lastPath;
      if (await _audioRecorder!.isRecording()) {
        lastPath = await _audioRecorder!.stop();
      }

      await _audioRecorder!.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: filePath,
      );

      if (lastPath != null) {
        _processAmbientAudioSlice(lastPath);
      }

      _micSliceTimer?.cancel();
      _micSliceTimer = Timer(const Duration(seconds: 7), () {
        _startRecordingNextMicSlice();
      });
    } catch (e) {
      print("[AI Service] Error in mic recording slice: $e");
    }
  }

  Future<void> _processAmbientAudioSlice(String path) async {
    if (!_isMicTranslationActive) return;

    try {
      final file = File(path);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        final base64Audio = base64Encode(bytes);
        
        print("[AI Service] Processing ambient audio slice...");
        final translatedText = await _translateAmbientAudio(base64Audio, _targetLanguage);
        
        if (translatedText.isNotEmpty) {
          print("[AI Service] Ambient Translation: \"$translatedText\"");
          _subtitleController.add(translatedText);

          final audioBytes = await _synthesizeSpeech(translatedText, _targetLanguage);
          if (audioBytes != null && audioBytes.isNotEmpty) {
            final tempDir = await getTemporaryDirectory();
            final ttsFile = File("${tempDir.path}/tts_ambient_${DateTime.now().millisecondsSinceEpoch}.mp3");
            await ttsFile.writeAsBytes(audioBytes);
            
            if (_isMicTranslationActive) {
              _playTtsAudio(ttsFile);
            }
          }
        }
      }
    } catch (e) {
      print("[AI Service] Error processing ambient slice: $e");
    }
  }

  Future<String> _translateAmbientAudio(String base64Wav, String targetLang) async {
    if (geminiApiKey == null || geminiApiKey!.isEmpty) return "";

    try {
      final uri = Uri.parse(
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$geminiApiKey");
      
      final prompt =
          "Transcribe this audio and translate it to target language ISO '$targetLang'. "
          "Return ONLY the translated text in the target language. Do not include transcription, explanations, notes, or code blocks. "
          "If the audio has no speech or is silent, return an empty string.";

      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          "contents": [
            {
              "parts": [
                {
                  "inlineData": {
                    "mimeType": "audio/wav",
                    "data": base64Wav,
                  }
                },
                {"text": prompt}
              ]
            }
          ]
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final String textResult = data['candidates'][0]['content']['parts'][0]['text'];
        return textResult.trim();
      } else {
        print("[Gemini Ambient] API error: ${response.statusCode} - ${response.body}");
      }
    } catch (e) {
      print("[Gemini Ambient] Error calling Gemini: $e");
    }
    return "";
  }

  /// Translates and plays a DOM scraping subtitle string directly
  Future<void> translateAndSpeakDOMSubtitle(String text) async {
    if (!_isTranslationActive) return;
    
    try {
      print("[AI Service] Translating DOM subtitle: \"$text\"");
      final translated = await _translateText(text, _targetLanguage);
      
      print("[AI Service] DOM translation: \"$translated\"");
      _subtitleController.add(translated);

      final audioBytes = await _synthesizeSpeech(translated, _targetLanguage);
      if (audioBytes != null && audioBytes.isNotEmpty) {
        final tempDir = await getTemporaryDirectory();
        final file = File("${tempDir.path}/tts_dom_${DateTime.now().millisecondsSinceEpoch}.mp3");
        await file.writeAsBytes(audioBytes);
        
        if (_isTranslationActive) {
          _playTtsAudio(file);
        }
      }
    } catch (e) {
      print("[AI Service] DOM translation/TTS failed: $e");
    }
  }

  /// Prepares translation segments for the active media resource
  Future<void> prepareTranslation(String mediaPath, bool isWeb, {String? youtubeVideoId}) async {
    _mediaPath = mediaPath;
    _isWeb = isWeb;
    _youtubeVideoId = youtubeVideoId;

    if (!_isTranslationActive) return;

    _segments.clear();
    _translatedWindows.clear();
    _synthesizingSegments.clear();

    print("[AI Service] Preparing translation for: $_mediaPath (Web: $_isWeb)");

    // If it's a YouTube video, try to pull the caption tracks immediately
    if (youtubeVideoId != null && youtubeVideoId.isNotEmpty) {
      _fetchYouTubeTranscript(youtubeVideoId);
    }
  }

  /// Update the current playback position from the UI layer to sync subtitles and TTS triggers
  void updatePlaybackPosition(int positionMs) {
    if (!_isTranslationActive) return;

    // Check if we need to load/transcribe the current or next 30-second block (for non-YouTube, or fallback)
    if (_segments.isEmpty && !_isFetchingYouTubeTranscript) {
      final int currentWindow = (positionMs ~/ 30000) * 30;
      _triggerLocalBlockTranslation(currentWindow);

      // Look ahead: if we are 15s into the current block, pre-fetch the next block
      if (positionMs % 30000 > 15000) {
        _triggerLocalBlockTranslation(currentWindow + 30);
      }
    }

    // Playback watcher triggers
    _triggerActiveSpeech(positionMs);
    _preSynthesizeAhead(positionMs);
  }

  /// Fetches closed captions directly from YouTube and translates them in batches
  Future<void> _fetchYouTubeTranscript(String videoId) async {
    if (_isFetchingYouTubeTranscript) return;
    _isFetchingYouTubeTranscript = true;

    try {
      print("[AI Service] Fetching YouTube transcript for video ID: $videoId");
      final rawSegments = await YouTubeTranscriptService.fetchTranscript(videoId, _targetLanguage);

      if (rawSegments.isNotEmpty) {
        // If YouTube auto-translated them directly to target language, parse them
        for (var raw in rawSegments) {
          _segments.add(TranslationSegment(
            startMs: raw.startMs,
            endMs: raw.startMs + raw.durationMs,
            text: raw.text,
          ));
        }
        print("[AI Service] Successfully imported ${rawSegments.length} YouTube segments directly.");
      } else {
        print("[AI Service] YouTube transcript empty. Will fallback to real-time audio chunk translation.");
      }
    } catch (e) {
      print("[AI Service] Error loading YouTube transcript: $e");
    } finally {
      _isFetchingYouTubeTranscript = false;
    }
  }

  /// Extracts and translates a local video audio block using Gemini API Free Tier
  Future<void> _triggerLocalBlockTranslation(int startSeconds) async {
    if (_translatedWindows.contains(startSeconds)) return;
    _translatedWindows.add(startSeconds);

    if (_isWeb && (_youtubeVideoId == null || _youtubeVideoId!.isEmpty)) {
      // General web page videos (non-YouTube / DRM-protected) can't extract audio track, so we rely on subtitle injection.
      return;
    }

    print("[AI Service] Requesting translation block for offset: ${startSeconds}s");

    try {
      File? audioSlice;
      if (!_isWeb && _mediaPath.isNotEmpty) {
        // Extract 30s audio segment from local video file
        audioSlice = await AudioExtractorService.extractAudio(_mediaPath,
            startSeconds: startSeconds, durationSeconds: 30);
      } else if (_isWeb && _youtubeVideoId != null && _youtubeVideoId!.isNotEmpty) {
        // For YouTube videos with no captions, we could fetch streams (omitted for brevity, or we can fetch transcripts)
        return;
      }

      if (audioSlice != null && await audioSlice.exists()) {
        final bytes = await audioSlice.readAsBytes();
        final base64Audio = base64Encode(bytes);

        // Call Gemini multimodal model to transcribe and translate in one call
        final translatedSegments = await _transcribeAndTranslateAudio(base64Audio, _targetLanguage);

        for (var segment in translatedSegments) {
          // Adjust timestamps to be absolute from media start
          final absoluteStart = (startSeconds * 1000) + segment.startMs;
          final absoluteEnd = (startSeconds * 1000) + segment.endMs;

          _segments.add(TranslationSegment(
            startMs: absoluteStart,
            endMs: absoluteEnd,
            text: segment.text,
          ));
        }

        print("[AI Service] Block ${startSeconds}s parsed into ${_segments.length} timeline segments.");
      }
    } catch (e) {
      print("[AI Service] Local block translation error at ${startSeconds}s: $e");
      _translatedWindows.remove(startSeconds); // Allow retry
    }
  }

  /// Calls Gemini API to transcribe and translate audio data
  Future<List<TranscriptSegment>> _transcribeAndTranslateAudio(
      String base64Wav, String targetLang) async {
    if (geminiApiKey == null || geminiApiKey!.isEmpty) {
      print("[AI Service] Gemini API key missing. Cannot translate audio chunks.");
      return [];
    }

    try {
      final uri = Uri.parse(
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$geminiApiKey");
      
      final prompt =
          "Transcribe this audio and translate it to target language ISO '$targetLang'. "
          "Return the result as a valid JSON array of segments. Each segment must be an object with "
          "startMs (integer, start time relative to chunk in milliseconds), "
          "endMs (integer, end time relative to chunk in milliseconds), "
          "and text (string, translated text in target language). "
          "Return ONLY the raw JSON block, do not include markdown blocks or any text outside the JSON array. "
          "Example output format: [{\"startMs\": 1200, \"endMs\": 3400, \"text\": \"தமிழ்\"}]";

      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          "contents": [
            {
              "parts": [
                {
                  "inlineData": {
                    "mimeType": "audio/wav",
                    "data": base64Wav,
                  }
                },
                {"text": prompt}
              ]
            }
          ]
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        String textResult = data['candidates'][0]['content']['parts'][0]['text'];
        
        // Clean markdown backticks if any
        if (textResult.contains("```")) {
          final firstIdx = textResult.indexOf("[");
          final lastIdx = textResult.lastIndexOf("]");
          if (firstIdx != -1 && lastIdx != -1) {
            textResult = textResult.substring(firstIdx, lastIdx + 1);
          }
        }

        final List<dynamic> parsedList = jsonDecode(textResult.trim());
        return parsedList
            .map((item) => TranscriptSegment(
                  startMs: item['startMs'] ?? 0,
                  durationMs: (item['endMs'] ?? 0) - (item['startMs'] ?? 0),
                  text: item['text'] ?? "",
                ))
            .toList();
      } else {
        print("[Gemini Audio] API error: ${response.statusCode} - ${response.body}");
      }
    } catch (e) {
      print("[Gemini Audio] Error calling Gemini: $e");
    }
    return [];
  }

  /// Helper to translate text using Gemini or Google Translate Fallback
  Future<String> _translateText(String text, String targetLanguage) async {
    if (geminiApiKey != null && geminiApiKey!.isNotEmpty) {
      try {
        final uri = Uri.parse(
            "https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$geminiApiKey");
        final response = await http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            "contents": [
              {
                "parts": [
                  {
                    "text":
                        "Translate the following text to language ISO '$targetLanguage'. Return ONLY the translated string and nothing else: \"$text\""
                  }
                ]
              }
            ]
          }),
        );

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final String translated = data['candidates'][0]['content']['parts'][0]['text'];
          return translated.trim();
        }
      } catch (e) {
        print("[Gemini Translate] Error: $e");
      }
    }

    // Fallback to Google Translate client API (unlimited & free)
    try {
      final url =
          "https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=$targetLanguage&dt=t&q=${Uri.encodeComponent(text)}";
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        final buffer = StringBuffer();
        for (var item in data[0]) {
          buffer.write(item[0]);
        }
        return buffer.toString().trim();
      }
    } catch (e) {
      print("[Google Translate Fallback] Error: $e");
    }

    return text;
  }

  /// Synthesizes translated text into speech using Microsoft Edge-TTS
  Future<Uint8List?> _synthesizeSpeech(String text, String languageCode) async {
    String voice = "ta-IN-PallaviNeural"; // Default Tamil
    if (languageCode == "es") voice = "es-ES-ElviraNeural";
    if (languageCode == "fr") voice = "fr-FR-DeniseNeural";
    if (languageCode == "de") voice = "de-DE-AmalaNeural";
    if (languageCode == "hi") voice = "hi-IN-MadhurNeural";
    if (languageCode == "en") voice = "en-US-EmmaNeural";

    return await _ttsClient.synthesize(text, voice: voice);
  }

  /// Pre-synthesize the voice dub audio for segments 15-20 seconds ahead of current playback position
  void _preSynthesizeAhead(int positionMs) {
    // Find segments that start within the next 20 seconds and haven't been synthesized
    final targetSegments = _segments.where((seg) =>
        seg.startMs > positionMs &&
        seg.startMs < positionMs + 20000 &&
        !seg.isSynthesized &&
        !_synthesizingSegments.contains(seg.startMs));

    for (var segment in targetSegments) {
      _synthesizeSegment(segment);
    }
  }

  Future<void> _synthesizeSegment(TranslationSegment segment) async {
    _synthesizingSegments.add(segment.startMs);
    try {
      print("[AI Service] Synthesizing speech for ahead segment starting at ${segment.startMs}ms: \"${segment.text}\"");
      
      // Perform text translation if needed (e.g. if we fetched english captions and target is Tamil)
      // Since YouTube transcript auto-translate already translated it, text might be in target lang.
      // If it has non-target language characters, translate it first.
      String textToSpeak = segment.text;
      
      final audioBytes = await _synthesizeSpeech(textToSpeak, _targetLanguage);
      if (audioBytes != null && audioBytes.isNotEmpty) {
        final tempDir = await getTemporaryDirectory();
        final file = File("${tempDir.path}/tts_dub_${segment.startMs}.mp3");
        await file.writeAsBytes(audioBytes);
        segment.audioFile = file;
        segment.isSynthesized = true;
        print("[AI Service] Synthesized segment starting at ${segment.startMs}ms.");
      }
    } catch (e) {
      print("[AI Service] Failed to synthesize segment at ${segment.startMs}ms: $e");
    } finally {
      _synthesizingSegments.remove(segment.startMs);
    }
  }

  /// Monitor and trigger vocal speech if playhead reaches segment start time
  void _triggerActiveSpeech(int positionMs) {
    for (var segment in _segments) {
      // Trigger if current position is within segment window and not spoken yet
      if (positionMs >= segment.startMs && positionMs < segment.endMs && !segment.isSpoken) {
        segment.isSpoken = true;
        
        // Show subtitle overlay
        _subtitleController.add(segment.text);

        // If audio file exists, play it!
        if (segment.isSynthesized && segment.audioFile != null) {
          _playTtsAudio(segment.audioFile!);
        } else {
          // If not synthesized yet, synthesize on the fly
          _synthesizeAndPlayImmediately(segment);
        }
      }
    }
  }

  Future<void> _synthesizeAndPlayImmediately(TranslationSegment segment) async {
    try {
      final audioBytes = await _synthesizeSpeech(segment.text, _targetLanguage);
      if (audioBytes != null && audioBytes.isNotEmpty) {
        final tempDir = await getTemporaryDirectory();
        final file = File("${tempDir.path}/tts_dub_${segment.startMs}.mp3");
        await file.writeAsBytes(audioBytes);
        segment.audioFile = file;
        segment.isSynthesized = true;
        
        // Play only if still in range
        _playTtsAudio(file);
      }
    } catch (e) {
      print("[AI Service] Immediately synthesize/play failed: $e");
    }
  }

  Future<void> _playTtsAudio(File audioFile) async {
    try {
      // Duck primary player track
      _mediaEngine.duckAudio();

      await _ttsPlayer.stop();
      await _ttsPlayer.setFilePath(audioFile.path);
      _ttsPlayer.play();
    } catch (e) {
      print("[AI Service] Play TTS audio failed: $e");
      _mediaEngine.restoreAudio();
    }
  }
}
