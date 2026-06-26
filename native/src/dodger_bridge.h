#ifndef DODGER_BRIDGE_H
#define DODGER_BRIDGE_H

#include <stdint.h>

#ifdef _WIN32
#define DODGER_EXPORT __declspec(dllexport)
#else
#define DODGER_EXPORT __attribute__((visibility("default")))
#endif

extern "C" {

// Initialize the native media player with the selected media resource.
DODGER_EXPORT int32_t dodger_initialize(const char* path);

// Start media playback.
DODGER_EXPORT void dodger_play();

// Pause media playback.
DODGER_EXPORT void dodger_pause();

// Stop and release native resources.
DODGER_EXPORT void dodger_stop();

// Set primary audio output track volume (0.0 to 1.0) for dynamic audio ducking.
DODGER_EXPORT void dodger_set_volume(float volume);

// Get current playback time in milliseconds.
DODGER_EXPORT int64_t dodger_get_position();

// Seek to a specific timestamp in milliseconds.
DODGER_EXPORT void dodger_seek_to(int64_t position_ms);

// Pull PCM data from the native player's circular buffer queue.
// Returns the number of bytes copied into out_buffer, or 0 if no audio frame is available.
DODGER_EXPORT int32_t dodger_read_audio_frame(uint8_t* out_buffer, int32_t max_length);

}

#endif // DODGER_BRIDGE_H
