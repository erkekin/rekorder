# Rekorder

Native macOS (15+) audio recorder. Swift package, no third-party dependencies.

## Commands

- Compile check: `swift build`
- Tests: `swift test`
- Build the app bundle: `./scripts/build-app.sh` (produces `build/Rekorder.app`)
- Run: `open build/Rekorder.app`

In a sandboxed agent shell SwiftPM cannot apply its own sandbox; add `--disable-sandbox` to `swift build` and `swift test`.

## Things to know

- Run the bundle, not `swift run`. A bare binary has no `Info.plist`, so macOS shows no permission prompts and delivers silent audio.
- The bundle is ad-hoc signed, so macOS may ask for the audio permissions again after each rebuild.
- Audio capture and the UI cannot be exercised headlessly (no audio hardware or display in a sandbox). Timing and matching logic lives in plain value types in `Sources/Rekorder/Audio/MeetingTracker.swift` so it can be unit tested; verify the rest by running the app.
- Core Audio sends no change notifications for `kAudioProcessPropertyIsRunningInput`, so `MeetingDetector` polls it.
- Selecting a device on `AVAudioEngine`'s input node triggers a configuration change that stops the engine; `MicrophoneCapture` reads the device with an IOProc instead.
- When checking that a recording worked, measure signal level (for example `ffmpeg -af astats`), not just file length: a permission problem produces a full-length file of silence.
