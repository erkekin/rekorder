# Rekorder

A lightweight, native macOS **menu bar** audio recorder built with SwiftUI, **Liquid Glass**, and **Core Audio Process Taps** (`AudioHardwareCreateProcessTap`) — capture **System Audio** and **Microphone** directly on macOS 15+ without installing any virtual audio drivers (no BlackHole, Soundflower, or Multi-Output Device hacks).

Lives cleanly in your menu bar (no Dock icon) with a floating **macOS Control Center-inspired Liquid Glass** panel, AirPods stereo protection, automatic meeting detection, and hands-free auto-stop.

## Screenshots

| Menu Bar Control Center | Recording Settings |
| :---: | :---: |
| ![Rekorder Menu Bar Control Center](docs/screenshots/control-center.png) | ![Rekorder Settings](docs/screenshots/settings.png) |

| Meeting Detection Settings | Recordings Manager |
| :---: | :---: |
| ![Rekorder Meeting Settings](docs/screenshots/meeting-settings.png) | ![Rekorder Recordings Manager](docs/screenshots/recordings-library.png) |

| Floating Meeting Prompt |
| :---: |
| ![Rekorder Floating Meeting Prompt](docs/screenshots/meeting-prompt.png) |

## Features

- **Menu Bar App with Control Center Liquid Glass UI**:
  - Runs as a Dock-free menu bar agent (`LSUIElement`) that opens a floating, borderless Control Center-style panel directly below the menu bar icon (native `.clear` Liquid Glass with interactive press/hover effects on macOS 26+, frosted material fallback on macOS 15).
  - Toggle **System Audio**, **Microphone**, and **Meetings** directly from glass pills; start/pause/stop (`⌘R`) from the transport tile with live elapsed time; monitor real-time System and Mic audio levels; and switch Mic Input or Track Output without leaving the menu bar.
  - Clicking the menu bar icon toggles the panel open/closed, and clicking outside or pressing `Esc` dismisses it. While recording, the menu bar shows a live red indicator and monospaced timer.
- **AirPods & Bluetooth Friendly**: Uses a private, tap-only Core Audio Process Tap (`CATapDescription`) that captures system audio before it hits output hardware — works with AirPods, Bluetooth headphones, speakers, and external DACs without breaking volume controls.
- **AirPods Stereo Quality Protection**:
  - Recording **System Audio only** keeps AirPods in full-quality **A2DP stereo**.
  - Recording **System Audio + Microphone** automatically prefers your Mac's built-in mic (configurable in Settings) so macOS doesn't downgrade AirPods to low-bandwidth hands-free (HFP) mode.
  - Direct Core Audio IOProc microphone capture (instead of `AVAudioEngine`) avoids configuration-change stops when switching input devices, and independent `AVAudioConverter` resampling cleanly mixes mismatched sample rates (e.g., 48 kHz stereo system audio + 16/24 kHz mono Bluetooth mic).
- **Automatic Meeting Detection & Recording**:
  - Watches for apps using the microphone (live mic-activity status is shown right in the **Meetings** pill and tooltip).
  - When a configured meeting app (Zoom, Microsoft Teams, Slack, Webex, FaceTime, or a browser) holds the microphone for 3 seconds, a non-activating floating Liquid Glass prompt offers to start recording — or starts immediately without asking if you enable **Auto-Start** in Settings.
  - **Smart Auto-Stop**: Recordings started via meeting detection stop automatically once the meeting app releases the microphone and system audio has been quiet for 20 seconds, or after a configurable stretch of total silence (30s–10m, or never). A floating notice lets you reveal the saved file in Finder right away.
  - **Editable Meeting App List**: Add or remove apps in **Settings → Meetings** by picking from apps currently using the microphone, choosing any `.app` from `/Applications`, or restoring defaults.
- **Merged or Separate Tracks**: Record System Audio and Microphone into a **Merged** stereo file, **Separate** `(System)` / `(Mic)` files, or **Both**.
- **Flexible Formats**: Export **M4A (AAC 192 kbps)** or **WAV (24-bit Lossless PCM)** at **44.1 kHz** or **48 kHz**.
- **Built-in Recordings Manager**: Open from the Control Center panel to browse past recordings organized by date (`~/Music/Rekorder/YYYY-MM-DD/`), play back with scrubber, rename, reveal in Finder, or move to Trash.
- **macOS Desktop Widgets (`WidgetKit`)**: Small and Medium desktop widgets showing live recording status, ticking timer, active sources/meeting, recent recordings, and interactive **Record / Pause / Stop** buttons.
- **Siri, Spotlight Actions & Shortcuts (`AppIntents` + `CoreSpotlight`)**: Start, stop, pause/resume, check status, configure sources/meeting detection, search & play back recordings, or chain your latest capture into workflows directly from **Siri**, **Spotlight (`⌘Space`)**, or the macOS **Shortcuts** app.
- **Command-Line Tool (`rekorder`)**: Query recordings (`last`, `list`) and control the running app (`status`, `start`, `stop`, `pause`, `resume`) from your terminal, scripts, or AI agents with `--json` output and structured exit codes.
- **100% Local & Private**: Zero external dependencies, zero telemetry, unlimited recording duration.

## Requirements

- **macOS 15.0 (Sequoia)** or later (**macOS 26+** for native Liquid Glass)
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

> **Note:** Run `build/Rekorder.app` rather than `swift run`. macOS permission prompts rely on the app bundle's `Info.plist`; running the bare binary skips the prompts and delivers silence instead of audio. Because the bundle is ad-hoc signed, macOS may ask for audio permissions again after a rebuild.

## Command-Line Tool (`rekorder`)

`./scripts/build-app.sh` bundles a CLI binary inside the app at `Rekorder.app/Contents/Helpers/rekorder` (also built as `.build/debug/rekorder-cli` during development). Symlink it onto your `PATH` to use it anywhere:

```bash
ln -sf /Applications/Rekorder.app/Contents/Helpers/rekorder /usr/local/bin/rekorder
```

### Query Recordings (no running app required)

Reads your configured recordings folder directly:

```bash
rekorder last                      # Most recent recording and its track file paths
rekorder list --limit 10           # Newest 10 recordings
rekorder last --json               # Machine-readable JSON output
rekorder list --dir ~/Recordings   # Override recordings directory
```

Recordings made with separate tracks list each file by role: `main`, `system`, and `microphone`.

### Control the Running App

Talks to Rekorder over a local Unix domain socket (`~/Library/Application Support/Rekorder/control.sock`, one JSON line per request/reply):

```bash
rekorder status          # Running state, elapsed time, active meeting, last recording
rekorder start           # Start recording (launches Rekorder automatically if needed)
rekorder pause           # Pause the current recording
rekorder resume          # Resume a paused recording
rekorder stop            # Stop recording and print the saved file path
rekorder status --json   # JSON output for scripts and agents
```

**Exit codes:** `0` success, `1` command refused or failed, `2` usage error, `3` Rekorder is not running.

## Testing

Meeting detection debouncing, bundle ID matching, and auto-stop rules live in pure value types (`MeetingTracker.swift`) so they can be unit tested without audio hardware:

```bash
swift test
```

## Permissions

On first recording, macOS will ask for:
- **System Audio Recording Only** (`NSAudioCaptureUsageDescription`) — required to tap system audio (does *not* require full Screen Recording permission).
- **Microphone** (`NSMicrophoneUsageDescription`) — only requested when Microphone recording is enabled.

Meeting detection needs no extra permission: it only polls Core Audio's `kAudioProcessPropertyIsRunningInput` to see which apps are using the microphone, not their audio.

## Architecture

```
Sources/
├── Rekorder/                       # macOS SwiftUI app
│   ├── Audio/
│   │   ├── CoreAudioHelpers.swift      # Safe Core Audio property & process object helpers
│   │   ├── SystemAudioTap.swift        # CATapDescription + private tap-only aggregate device
│   │   ├── MicrophoneCapture.swift     # Direct Core Audio IOProc input capture with device selection
│   │   ├── AudioMixerWriter.swift      # Real-time AVAudioConverter resampler, mixer & M4A/WAV writer
│   │   ├── RecordingCoordinator.swift  # Recording lifecycle, timer, permissions & library scanner
│   │   ├── MeetingDetector.swift       # Polls Core Audio for apps currently using the microphone
│   │   ├── MeetingTracker.swift        # Meeting start/end debounce & auto-stop policy (unit tested)
│   │   ├── AutoRecordController.swift  # Native macOS notifications, toolbar-anchored Liquid Glass fallback & auto-stop
│   │   ├── RemoteControl.swift         # Answers CLI commands over the local control socket
│   │   └── WidgetSyncController.swift  # Syncs live recorder state & recent captures to the desktop widget
│   ├── Intents/
│   │   └── RekorderIntents.swift       # AppIntents, RecordingAppEntity & AppShortcutsProvider (Spotlight + Shortcuts)
│   ├── Models/
│   │   ├── RecordingModels.swift       # Settings, formats, track modes, meeting apps & recording metadata
│   │   └── AudioDevices.swift          # Live Core Audio device monitor + AirPods detection
│   ├── Playback/
│   │   └── AudioPlayerManager.swift    # AVAudioPlayer playback for Recordings Manager
│   └── Views/
│       ├── ControlCenterPanelController.swift # NSStatusItem, borderless floating NSPanel & window management
│       ├── ControlCenterView.swift            # Control Center-style Liquid Glass menu bar UI
│       ├── LiquidGlassSupport.swift           # macOS 26+ Liquid Glass modifiers, buttons & capsule level bars
│       ├── RecordingsLibraryView.swift        # Date-grouped recordings manager with inline player
│       ├── SettingsView.swift                 # Unified-toolbar settings (Recording & Meetings)
│       ├── MeetingSettingsView.swift          # Detection options, silence timeout & editable meeting app list
│       └── MeetingPromptPanel.swift           # Non-activating floating Liquid Glass prompt & auto-stop notices
├── RekorderCore/                   # Shared library used by both the app and the CLI
│   ├── RecordingLibrary.swift          # Scans recordings folder and groups multi-track files
│   ├── RekorderDefaults.swift          # Shared app defaults & output directory lookup
│   ├── ControlProtocol.swift           # JSON request/response types & socket path
│   ├── ControlSocket.swift             # Unix domain socket server & client
│   ├── RekorderCommand.swift           # CLI argument parsing, formatting & command dispatch
│   └── WidgetState.swift               # Shared snapshot model & container storage for the desktop widget
├── RekorderCLI/
│   └── main.swift                      # Thin executable entry point for rekorder-cli
└── RekorderWidget/
    └── RekorderWidget.swift            # Small & Medium WidgetKit desktop widgets with interactive AppIntents

Tests/RekorderTests/
├── MeetingTrackerTests.swift       # Start/end debounce & meeting lifecycle tests
├── AutoStopPolicyTests.swift       # Silence & post-meeting auto-stop policy tests
├── MeetingAppTests.swift           # Bundle ID prefix matching tests
├── RekorderCommandTests.swift      # CLI recording listing, JSON output & exit code tests
└── ControlSocketTests.swift        # Unix socket protocol & remote control tests
```

## License

MIT
