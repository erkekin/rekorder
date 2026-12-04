# Rekorder

A lightweight, native macOS audio recorder built with SwiftUI and **Core Audio Process Taps** (`AudioHardwareCreateProcessTap`) — capture **System Audio** and **Microphone** directly on macOS 15+ without installing any virtual audio drivers (no BlackHole, Soundflower, or Multi-Output Device hacks).

Designed to work seamlessly while listening on **AirPods** or any Bluetooth headphones.

## Screenshots

| Main Recorder | Settings |
| :---: | :---: |
| ![Rekorder Main Window](docs/screenshots/main-window.png) | ![Rekorder Settings](docs/screenshots/settings.png) |

| Recordings Manager |
| :---: |
| ![Rekorder Recordings Manager](docs/screenshots/recordings-library.png) |

## Features

- **AirPods & Bluetooth Friendly**: Uses a private, tap-only Core Audio Process Tap (`CATapDescription`) that captures system audio before it hits output hardware — works with AirPods, Bluetooth headphones, speakers, and external DACs without breaking volume controls.
- **AirPods Stereo Quality Protection**:
  - Recording **System Audio only** keeps AirPods in full-quality **A2DP stereo**.
  - Recording **System Audio + Microphone** automatically prefers your Mac's built-in mic (configurable in Settings) so macOS doesn't downgrade AirPods to low-bandwidth hands-free (HFP) mode.
  - Independent `AVAudioConverter` resampling lets you safely mix mismatched sample rates (e.g., 48 kHz stereo system audio + 16/24 kHz mono Bluetooth mic) if you choose the AirPods mic.
- **Merged or Separate Tracks**: Record System Audio and Microphone into a **Merged** stereo file, **Separate** `(System)` / `(Mic)` files, or **Both**.
- **Flexible Formats**: Export **M4A (AAC 192 kbps)** or **WAV (24-bit Lossless PCM)** at **44.1 kHz** or **48 kHz**.
- **Built-in Recordings Manager**: Browse past recordings organized by date (`~/Music/Rekorder/YYYY-MM-DD/`), play back with scrubber, rename, reveal in Finder, or move to Trash.
- **Automatic Meeting Recording**: Notices when a meeting app (Zoom, Teams, Slack, Webex, FaceTime, or a browser) opens the microphone and offers to record — or starts on its own if you prefer. Recordings started this way stop automatically once the meeting app releases the microphone, or after a configurable stretch of silence. The list of meeting apps is editable in Settings.
- **Menu Bar Controls**: Start, pause, resume, or stop recordings from anywhere in the menu bar (`⌘R` shortcut in main window).
- **100% Local & Private**: Zero external dependencies, zero telemetry, unlimited recording duration.

## Requirements

- **macOS 15.0 (Sequoia)** or later
- **Xcode / Swift 6** toolchain (to build from source)

## Build & Run

```bash
git clone git@github.com:erkekin/rekorder.git
cd rekorder
./scripts/build-app.sh release
open build/Rekorder.app
```

To install into `/Applications`:

```bash
cp -R build/Rekorder.app /Applications/
```

Run the app bundle rather than `swift run`: the permission prompts come from the bundle's `Info.plist`, and without them macOS delivers silence instead of audio.

To run the tests:

```bash
swift test
```

### Permissions

On first recording, macOS will ask for:
- **System Audio Recording Only** (`NSAudioCaptureUsageDescription`) — required to tap system audio (does *not* require full Screen Recording permission).
- **Microphone** (`NSMicrophoneUsageDescription`) — only requested when Microphone recording is enabled.

Meeting detection needs no extra permission: it only reads which apps are using the microphone, not their audio.

## Architecture

```
Sources/Rekorder/
├── Audio/
│   ├── CoreAudioHelpers.swift      # Safe Core Audio property & process object helpers
│   ├── SystemAudioTap.swift        # CATapDescription + private tap-only aggregate device
│   ├── MicrophoneCapture.swift     # Core Audio IOProc input capture with device selection
│   ├── AudioMixerWriter.swift      # Real-time AVAudioConverter resampler, mixer & M4A/WAV writer
│   ├── RecordingCoordinator.swift  # Recording lifecycle, timer, permissions & library scanner
│   ├── MeetingDetector.swift       # Polls which apps are using the microphone
│   ├── MeetingTracker.swift        # Meeting start/end and auto-stop decisions (pure logic, unit tested)
│   └── AutoRecordController.swift  # Prompts, auto-start and auto-stop for detected meetings
├── Models/
│   ├── RecordingModels.swift       # Settings, formats, track modes, recording metadata
│   └── AudioDevices.swift          # Live Core Audio device monitor + AirPods detection
├── Playback/
│   └── AudioPlayerManager.swift    # AVAudioPlayer playback for Recordings Manager
└── Views/
    ├── MainRecorderView.swift      # Main window with live dB meters & source toggles
    ├── LevelMeterView.swift        # Segmented stereo level meter
    ├── RecordingsLibraryView.swift # Date-grouped recordings manager with inline player
    ├── SettingsView.swift          # Output folder, format, track mode & AirPods guard
    ├── MeetingSettingsView.swift   # Meeting detection options & editable meeting app list
    ├── MeetingPromptPanel.swift    # Floating prompt for detected meetings and auto-stop notices
    └── MenuBarView.swift           # Menu bar popover controls
```

## License

MIT
