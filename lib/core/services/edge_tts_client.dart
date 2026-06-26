import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

class EdgeTTSClient {
  static const String _wsUrl =
      "wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/messenger/v1?trustedclienttoken=6A5AA1D4EAFF4E9FB37E23D68491D6F4";

  /// Generates a 32-character lowercase hex string to act as the Request ID
  String _generateRequestId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Synthesizes the given [text] to speech in [voice] (e.g. 'ta-IN-PallaviNeural')
  /// and returns the MP3 audio bytes.
  Future<Uint8List?> synthesize(String text, {required String voice, double speed = 0.0}) async {
    final requestId = _generateRequestId();
    final socketCompleter = Completer<Uint8List?>();
    final List<int> audioData = [];
    WebSocket? webSocket;

    try {
      // Connect to Microsoft Edge TTS WebSocket endpoint
      webSocket = await WebSocket.connect(
        _wsUrl,
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 Edg/120.0.0.0',
          'Origin': 'chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold',
        },
      );

      // 1. Send the speech.config message
      final configPayload = jsonEncode({
        "context": {
          "system": {
            "name": "SpeechSDK",
            "version": "1.30.0",
            "build": "JavaScript",
            "lang": "JavaScript"
          },
          "os": {
            "platform": "Browser",
            "name": "Chrome",
            "version": "115.0.0.0"
          }
        }
      });

      final configMsg =
          "Content-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n$configPayload";
      webSocket.add(configMsg);

      // Determine speaking rate adjustment
      final rateStr = speed >= 0 ? "+${(speed * 100).toInt()}%" : "${(speed * 100).toInt()}%";

      // Determine language code from voice prefix
      final voiceParts = voice.split('-');
      final langCode = voiceParts.length >= 2 ? "${voiceParts[0]}-${voiceParts[1]}" : "ta-IN";

      // 2. Send the SSML synthesis request
      final ssmlPayload =
          "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='$langCode'>"
          "<voice name='$voice'>"
          "<rate speed='$rateStr'/><pitch pitch='+0Hz'/>$text"
          "</voice></speak>";

      final ssmlMsg =
          "X-RequestId:$requestId\r\nContent-Type:application/ssml+xml\r\nPath:ssml\r\n\r\n$ssmlPayload";
      webSocket.add(ssmlMsg);

      // 3. Listen for responses from the WebSocket
      webSocket.listen(
        (message) {
          if (message is String) {
            // Handle metadata text message
            if (message.contains("Path:turn.end")) {
              // End of speech transmission
              if (!socketCompleter.isCompleted) {
                socketCompleter.complete(Uint8List.fromList(audioData));
              }
              webSocket?.close();
            }
          } else if (message is List<int>) {
            // Handle binary audio frame chunk
            final bytes = Uint8List.fromList(message);
            if (bytes.length > 2) {
              // Binary format: 2-byte header length, then header UTF-8 text, then raw MP3 audio payload
              final int headerLength = (bytes[0] << 8) | bytes[1];
              if (bytes.length >= 2 + headerLength) {
                final audioPayload = bytes.sublist(2 + headerLength);
                audioData.addAll(audioPayload);
              }
            }
          }
        },
        onError: (err) {
          print("[EdgeTTS] WebSocket error: $err");
          if (!socketCompleter.isCompleted) {
            socketCompleter.complete(null);
          }
          webSocket?.close();
        },
        onDone: () {
          if (!socketCompleter.isCompleted) {
            socketCompleter.complete(audioData.isNotEmpty ? Uint8List.fromList(audioData) : null);
          }
        },
        cancelOnError: true,
      );
    } catch (e) {
      print("[EdgeTTS] Failed to connect or synthesize: $e");
      if (!socketCompleter.isCompleted) {
        socketCompleter.complete(null);
      }
      webSocket?.close();
    }

    return socketCompleter.future;
  }
}
