#include "dodger_bridge.h"
#include <iostream>
#include <thread>
#include <chrono>
#include <atomic>
#include <vector>
#include <mutex>
#include <queue>

// Structure for thread-safe audio packet queue
struct AudioPacket {
    std::vector<uint8_t> data;
};

// Global State Mock for the Native Media Engine
struct PlayerState {
    std::atomic<bool> is_playing{false};
    std::atomic<float> volume{1.0f};
    std::atomic<int64_t> position_ms{0};
    
    std::queue<AudioPacket> audio_queue;
    std::mutex queue_mutex;
    
    std::thread audio_generator_thread;
};

static PlayerState g_player;

// Simulated thread mimicking the decoder's audio channel output.
// It writes decoded PCM packets into our queue.
void simulate_decoder_audio() {
    int32_t sample_rate = 16000; // 16kHz
    int32_t channels = 1;        // Mono
    // 20ms of audio at 16kHz, 16-bit mono:
    // 16000 * 0.02 = 320 samples. 320 samples * 2 bytes = 640 bytes.
    int32_t bytes_per_callback = 640; 
    std::vector<uint8_t> dummy_pcm(bytes_per_callback, 0);

    while (g_player.is_playing) {
        auto start = std::chrono::high_resolution_clock::now();

        // Push new audio frame to the queue
        {
            std::lock_guard<std::mutex> lock(g_player.queue_mutex);
            // Cap the queue at 100 packets (~2 seconds of audio buffer) to prevent memory bloating
            if (g_player.audio_queue.size() < 100) {
                g_player.audio_queue.push(AudioPacket{dummy_pcm});
            } else {
                // Drop oldest packet
                g_player.audio_queue.pop();
                g_player.audio_queue.push(AudioPacket{dummy_pcm});
            }
        }

        // Increment track position
        g_player.position_ms += 20;

        // Sleep to throttle to real-time (20ms per packet)
        auto elapsed = std::chrono::high_resolution_clock::now() - start;
        auto sleep_time = std::chrono::milliseconds(20) - std::chrono::duration_cast<std::chrono::milliseconds>(elapsed);
        if (sleep_time.count() > 0) {
            std::this_thread::sleep_for(sleep_time);
        }
    }
}

extern "C" {

DODGER_EXPORT int32_t dodger_initialize(const char* path) {
    std::cout << "[Dodger Native] Initializing media player for source: " << path << std::endl;
    
    // Clear any leftover packets in the queue
    std::lock_guard<std::mutex> lock(g_player.queue_mutex);
    while (!g_player.audio_queue.empty()) {
        g_player.audio_queue.pop();
    }
    
    g_player.position_ms = 0;
    return 1; // Success
}

DODGER_EXPORT void dodger_play() {
    if (g_player.is_playing) return;
    
    std::cout << "[Dodger Native] Playing media stream..." << std::endl;
    g_player.is_playing = true;
    g_player.audio_generator_thread = std::thread(simulate_decoder_audio);
}

DODGER_EXPORT void dodger_pause() {
    std::cout << "[Dodger Native] Pausing media stream..." << std::endl;
    g_player.is_playing = false;
    if (g_player.audio_generator_thread.joinable()) {
        g_player.audio_generator_thread.join();
    }
}

DODGER_EXPORT void dodger_stop() {
    std::cout << "[Dodger Native] Stopping and releasing player resources..." << std::endl;
    g_player.is_playing = false;
    if (g_player.audio_generator_thread.joinable()) {
        g_player.audio_generator_thread.join();
    }
}

DODGER_EXPORT void dodger_set_volume(float volume) {
    if (volume < 0.0f) volume = 0.0f;
    if (volume > 1.0f) volume = 1.0f;
    g_player.volume = volume;
    std::cout << "[Dodger Native] Volume adjusted to: " << volume << " (Dynamic Ducking)" << std::endl;
}

DODGER_EXPORT int64_t dodger_get_position() {
    return g_player.position_ms;
}

DODGER_EXPORT void dodger_seek_to(int64_t position_ms) {
    g_player.position_ms = position_ms;
    std::cout << "[Dodger Native] Seeked to timestamp: " << position_ms << "ms" << std::endl;
}

DODGER_EXPORT int32_t dodger_read_audio_frame(uint8_t* out_buffer, int32_t max_length) {
    std::lock_guard<std::mutex> lock(g_player.queue_mutex);
    
    if (g_player.audio_queue.empty()) {
        return 0;
    }
    
    AudioPacket packet = g_player.audio_queue.front();
    g_player.audio_queue.pop();
    
    int32_t copy_size = static_cast<int32_t>(packet.data.size());
    if (copy_size > max_length) {
        copy_size = max_length;
    }
    
    std::copy(packet.data.begin(), packet.data.begin() + copy_size, out_buffer);
    return copy_size;
}

}
