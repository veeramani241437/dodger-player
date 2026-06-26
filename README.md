# 🛡️ Dodger Player — Premium Media Hub & Serverless AI Dubbing Engine

Dodger Player is a premium, high-fidelity universal media player, manager, and sandboxed web browser inspired by the design aesthetics of the iOS Readdle Documents app. It features **"Dodger Engine (AI Translate)"**—a 100% serverless, zero-cost, real-time translation and voice dubbing engine that instantly overlays synchronized Tamil neural speech (`ta-IN-PallaviNeural`) on top of playing media.

Whether playing local files, browsing YouTube, or streaming on encrypted platforms like Hotstar and Amazon Prime Video, Dodger Player translates subtitles and ambient audio in real-time, completely client-side.

---

## 🚀 Key Features

*   📂 **Premium Readdle Documents Style File Manager**: Beautiful Light and Dark themes, grid/list file cards, dynamic image thumbnails, and category tabs (Videos, Audios, Photos) with context menus to Rename, Share, and Delete files.
*   🌐 **Secure Sandboxed Browser**: In-app browser with media interception. Detects streaming video URLs (like YouTube) and offers to play them inside the Dodger Engine player.
*   🎙️ **100% Serverless Neural TTS (Edge-TTS)**: Custom pure-Dart WebSocket implementation communicating directly with Microsoft's neural voices. authorize handshakes natively without requiring a python microservice backend.
*   🤖 **Dual AI Translation Modes**:
    *   **Option A (DOM Captions Translation)**: Scrapes on-screen subtitles/captions from YouTube, Hotstar, Prime, etc. using dynamic Javascript tracking, translates them on-the-fly via Google Translate web fallbacks, and speaks the dubbed Tamil overlay.
    *   **Option B (Ambient Microphone Dubbing)**: Uses double-buffered recording slices to record the device speaker output, transcribe and translate the speech via Google Gemini 1.5 Flash, and overlay vocal Tamil dubs. (Perfect for videos with no closed captions).
*   🚀 **Lag-Free Playback Optimization**: Throttled JavaScript and video playhead bridge channels (firing at most once per 250-300ms) to ensure smooth 60fps video rendering without blocking the UI thread.
*   🔊 **Seamless Multi-Track Mixing**: Custom configured global Android/iOS audio session attributes allowing the video audio track and synthesized Tamil TTS to play simultaneously, dynamically ducking the original video volume when TTS speaks and restoring it instantly upon completion.

---

## 🛠️ Technical Architecture

Dodger Player runs entirely on the client, utilizing a decoupled asynchronous pipeline:

```
                         ┌───────────────────────────────┐
                         │      Dodger Flutter App       │
                         └───────────────┬───────────────┘
                                         │
                  ┌──────────────────────┼──────────────────────┐
                  ▼                      ▼                      ▼
      ┌──────────────────────┐ ┌──────────────────────┐ ┌──────────────────────┐
      │  My Files Manager    │ │  Browser (WebView)   │ │  Settings Viewport   │
      │  • File Organization │ │  • DOM Caption Hook  │ │  • Theme / Lang Mode │
      │  • Image Viewer      │ │  • Auto-Pause Active │ │  • Gemini Key Input  │
      └──────────┬───────────┘ └──────────┬───────────┘ └──────────────────────┘
                 │                        │
                 └───────────┬────────────┘
                             ▼
               ┌─────────────────────────────┐
               │    AITranslationService     │
               └─────────────┬───────────────┘
                             │
               ┌─────────────┼─────────────┐
               ▼             ▼             ▼
        ┌──────────────┐┌────────────┐┌──────────────┐
        │  Gemini API  ││  Edge-TTS  ││  YouTube CC  │
        │  ASR/Trans   ││  WebSocket ││  Scraper     │
        └──────────────┘└────────────┘└──────────────┘
```

### 1. The Audio Ducking Mechanism
When the translation service synthesizes a Tamil voice overlay, it dynamically triggers a JavaScript volume sweep or controller callback. The target volume for the main video stream follows the transition:

$$V_{main}(t) = V_{user} \times [ 1.0 - D_{factor} \times Act(t) ]$$
$$V_{tts}(t)  = V_{user} \times Act(t)$$

Where:
*   $V_{user}$ is the master volume set by the user.
*   $D_{factor} = 0.8$ (representing an 80% volume duck of the main audio track).
*   $Act(t) \in [0, 1]$ represents the activation status of the TTS player.

### 2. High-Performance Bridge Throttling
Unlike standard implementations which pass video progression events (`timeupdate`) to Flutter up to 60 times a second, Dodger Player throttles event payloads using a JavaScript time diff limit:

```javascript
let lastSentTime = 0;
video.addEventListener('timeupdate', () => {
  let now = Date.now();
  if (now - lastSentTime >= 300) {
    lastSentTime = now;
    window.flutter_inappwebview.callHandler('onTimeUpdate', Math.floor(video.currentTime * 1000));
  }
});
```
This reduces message traffic across the WebView bridge by **90%**, freeing the UI thread to render smooth, lag-free 60fps videos.

---

## 💻 Setup and Installation

### Prerequisites
1.  [Flutter SDK](https://docs.flutter.dev/get-started/install) (v3.0.0 or higher)
2.  Android SDK (API Level 21+) or iOS SDK (iOS 12.0+)
3.  A physical device (recommended for testing audio mixing and microphone recording)

### Getting Started

1.  **Clone the Repository**:
    ```bash
    git clone https://github.com/veeramani241437/dodger-player.git
    cd "dodger player"
    ```

2.  **Install Dependencies**:
    ```bash
    flutter pub get
    ```

3.  **Run the Application**:
    ```bash
    flutter run
    ```

### App Configuration (Settings)
*   **Gemini API Key**: Paste your free Google Gemini API key in the app Settings screen. This is required for **Option B (Ambient Microphone Dubbing)** to transcribe/translate audio clips.
*   **Google Translate Fallback**: If you do not specify a Gemini API key, the app automatically translates closed captions using a free, keyless fallback translation API.

---

## 📂 Project Structure

```
lib/
├── core/
│   ├── native/                 # C++ Native Bridge bindings (FFI)
│   └── services/               # Translation, Edge-TTS, and Youtube services
├── features/
│   ├── browser/                # Tab 2: Sandboxed Browser Viewport
│   ├── file_manager/           # Tab 1: Readdle Documents File Manager
│   ├── player/                 # Immersive Gesture Player & Image Viewer
│   └── settings/               # Tab 3: Configurations & Themes
└── main.dart                   # Application Entry point & Tab shell
native/
├── src/                        # Native FFI Circular Audio Queue C++ source
└── CMakeLists.txt              # Native compile configurations
```
