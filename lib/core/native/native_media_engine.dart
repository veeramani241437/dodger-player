import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

// Native function signatures mapping C types to Dart types
typedef _dodger_initialize_C = ffi.Int32 Function(ffi.Pointer<Utf8> path);
typedef _dodger_initialize_Dart = int Function(ffi.Pointer<Utf8> path);

typedef _dodger_play_C = ffi.Void Function();
typedef _dodger_play_Dart = void Function();

typedef _dodger_pause_C = ffi.Void Function();
typedef _dodger_pause_Dart = void Function();

typedef _dodger_stop_C = ffi.Void Function();
typedef _dodger_stop_Dart = void Function();

typedef _dodger_set_volume_C = ffi.Void Function(ffi.Float volume);
typedef _dodger_set_volume_Dart = void Function(double volume);

typedef _dodger_get_position_C = ffi.Int64 Function();
typedef _dodger_get_position_Dart = int Function();

typedef _dodger_seek_to_C = ffi.Void Function(ffi.Int64 positionMs);
typedef _dodger_seek_to_Dart = void Function(int positionMs);

typedef _dodger_read_audio_frame_C = ffi.Int32 Function(
  ffi.Pointer<ffi.Uint8> outBuffer,
  ffi.Int32 maxLength,
);
typedef _dodger_read_audio_frame_Dart = int Function(
  ffi.Pointer<ffi.Uint8> outBuffer,
  int maxLength,
);

class NativeMediaEngine {
  static final NativeMediaEngine _instance = NativeMediaEngine._internal();
  factory NativeMediaEngine() => _instance;

  late ffi.DynamicLibrary _dylib;

  // Dart FFI function bindings
  late _dodger_initialize_Dart _initialize;
  late _dodger_play_Dart _play;
  late _dodger_pause_Dart _pause;
  late _dodger_stop_Dart _stop;
  late _dodger_set_volume_Dart _setVolume;
  late _dodger_get_position_Dart _getPosition;
  late _dodger_seek_to_Dart _seekTo;
  late _dodger_read_audio_frame_Dart _readAudioFrame;

  // Reusable native buffer for pulling frames
  late ffi.Pointer<ffi.Uint8> _nativeAudioBuffer;
  static const int _bufferSize = 2048;

  // Polling control
  Timer? _pollingTimer;

  // Streams for FFI outputs
  static final StreamController<Uint8List> _pcmStreamController = StreamController<Uint8List>.broadcast();
  Stream<Uint8List> get pcmStream => _pcmStreamController.stream;

  // Volume change stream for UI controller syncing (Ducking)
  static final StreamController<double> _volumeStreamController = StreamController<double>.broadcast();
  Stream<double> get volumeStream => _volumeStreamController.stream;

  bool _isLibraryLoaded = false;
  bool get isLibraryLoaded => _isLibraryLoaded;

  NativeMediaEngine._internal() {
    try {
      _loadLibrary();
      _bindFunctions();
      _allocateBuffer();
      _isLibraryLoaded = true;
      print("[NativeMediaEngine] Successfully loaded and bound native library.");
    } catch (e) {
      print("[NativeMediaEngine] WARNING: Failed to load native library: $e");
      _isLibraryLoaded = false;
    }
  }

  void _loadLibrary() {
    if (Platform.isWindows) {
      _dylib = ffi.DynamicLibrary.open('dodger_bridge.dll');
    } else if (Platform.isMacOS) {
      _dylib = ffi.DynamicLibrary.open('libdodger_bridge.dylib');
    } else if (Platform.isLinux) {
      _dylib = ffi.DynamicLibrary.open('libdodger_bridge.so');
    } else if (Platform.isAndroid) {
      _dylib = ffi.DynamicLibrary.open('libdodger_bridge.so');
    } else {
      _dylib = ffi.DynamicLibrary.process();
    }
  }

  void _bindFunctions() {
    _initialize = _dylib
        .lookup<ffi.NativeFunction<_dodger_initialize_C>>('dodger_initialize')
        .asFunction<_dodger_initialize_Dart>();

    _play = _dylib
        .lookup<ffi.NativeFunction<_dodger_play_C>>('dodger_play')
        .asFunction<_dodger_play_Dart>();

    _pause = _dylib
        .lookup<ffi.NativeFunction<_dodger_pause_C>>('dodger_pause')
        .asFunction<_dodger_pause_Dart>();

    _stop = _dylib
        .lookup<ffi.NativeFunction<_dodger_stop_C>>('dodger_stop')
        .asFunction<_dodger_stop_Dart>();

    _setVolume = _dylib
        .lookup<ffi.NativeFunction<_dodger_set_volume_C>>('dodger_set_volume')
        .asFunction<_dodger_set_volume_Dart>();

    _getPosition = _dylib
        .lookup<ffi.NativeFunction<_dodger_get_position_C>>('dodger_get_position')
        .asFunction<_dodger_get_position_Dart>();

    _seekTo = _dylib
        .lookup<ffi.NativeFunction<_dodger_seek_to_C>>('dodger_seek_to')
        .asFunction<_dodger_seek_to_Dart>();

    _readAudioFrame = _dylib
        .lookup<ffi.NativeFunction<_dodger_read_audio_frame_C>>('dodger_read_audio_frame')
        .asFunction<_dodger_read_audio_frame_Dart>();
  }

  void _allocateBuffer() {
    _nativeAudioBuffer = calloc<ffi.Uint8>(_bufferSize);
  }

  void _startAudioPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(milliseconds: 20), (timer) {
      _pollAudioFrame();
    });
  }

  void _stopAudioPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }

  void _pollAudioFrame() {
    final int bytesRead = _readAudioFrame(_nativeAudioBuffer, _bufferSize);
    if (bytesRead > 0) {
      final Uint8List view = _nativeAudioBuffer.asTypedList(bytesRead);
      _pcmStreamController.add(Uint8List.fromList(view));
    }
  }

  // API Wrapper calls
  int initialize(String mediaPath) {
    if (!_isLibraryLoaded) {
      print("[NativeMediaEngine] initialize skipped: native library not loaded.");
      return 0;
    }
    _stopAudioPolling();
    final nativePath = mediaPath.toNativeUtf8();
    try {
      return _initialize(nativePath);
    } finally {
      malloc.free(nativePath);
    }
  }

  void play() {
    if (!_isLibraryLoaded) {
      print("[NativeMediaEngine] play skipped: native library not loaded.");
      return;
    }
    _play();
    _startAudioPolling();
  }

  void pause() {
    if (!_isLibraryLoaded) {
      print("[NativeMediaEngine] pause skipped: native library not loaded.");
      return;
    }
    _pause();
    _stopAudioPolling();
  }

  void stop() {
    if (!_isLibraryLoaded) {
      print("[NativeMediaEngine] stop skipped: native library not loaded.");
      return;
    }
    _stop();
    _stopAudioPolling();
  }

  void seekTo(int positionMs) {
    if (!_isLibraryLoaded) return;
    _seekTo(positionMs);
  }

  int getPosition() {
    if (!_isLibraryLoaded) return 0;
    return _getPosition();
  }

  // Primary ducking triggers
  void duckAudio() {
    if (!_isLibraryLoaded) {
      _volumeStreamController.add(0.2); // Notify active UI players to sync ducking
      return;
    }
    _setVolume(0.2); // Duck original media track to 20%
    _volumeStreamController.add(0.2); // Notify active UI players to sync ducking
  }

  void restoreAudio() {
    if (!_isLibraryLoaded) {
      _volumeStreamController.add(1.0); // Notify active UI players to restore volume
      return;
    }
    _setVolume(1.0); // Restore to 100% volume
    _volumeStreamController.add(1.0); // Notify active UI players to restore volume
  }

  void dispose() {
    _stopAudioPolling();
    if (_isLibraryLoaded) {
      try {
        calloc.free(_nativeAudioBuffer);
      } catch (e) {
        print("[NativeMediaEngine] Error freeing native audio buffer: $e");
      }
    }
  }
}
