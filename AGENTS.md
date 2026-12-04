# Rekorder

Native macOS (15+) audio recorder. Swift package, no third-party dependencies.

## Commands

- Compile check: `swift build`
- Tests: `swift test`
- Build the app bundle: `./scripts/build-app.sh` (produces `build/Rekorder.app`)
- Run: `open build/Rekorder.app`
- Command-line tool: built as `rekorder-cli`, bundled at `build/Rekorder.app/Contents/Helpers/rekorder`. During development run `.build/debug/rekorder-cli`.

In a sandboxed agent shell SwiftPM cannot apply its own sandbox; add `--disable-sandbox` to `swift build` and `swift test`. Such shells also forbid Unix domain sockets, so the `ControlSocketTests` that need a server skip themselves there; run `swift test` in a normal terminal to exercise them.

## Layout

- `Sources/Rekorder`: the app.
- `Sources/RekorderCore`: code shared by the app and the command-line tool (recordings library, shared defaults, the control socket, the tool's commands). The tool's logic lives here so tests can call it.
- The tool controls the running app over a Unix socket at `~/Library/Application Support/Rekorder/control.sock`: one JSON request line, one JSON reply line. `RemoteControl` in the app answers it. `last` and `list` read the recordings folder directly and need neither the app nor the socket.
- `Sources/RekorderCLI`: a thin `main.swift` around `RekorderCommand.run`.

## Things to know

- Run the bundle, not `swift run`. A bare binary has no `Info.plist`, so macOS shows no permission prompts and delivers silent audio.
- The bundle is ad-hoc signed, so macOS may ask for the audio permissions again after each rebuild.
- Audio capture and the UI cannot be exercised headlessly (no audio hardware or display in a sandbox). Timing and matching logic lives in plain value types in `Sources/Rekorder/Audio/MeetingTracker.swift` so it can be unit tested; verify the rest by running the app.
- Core Audio sends no change notifications for `kAudioProcessPropertyIsRunningInput`, so `MeetingDetector` polls it.
- Selecting a device on `AVAudioEngine`'s input node triggers a configuration change that stops the engine; `MicrophoneCapture` reads the device with an IOProc instead.
- When checking that a recording worked, measure signal level (for example `ffmpeg -af astats`), not just file length: a permission problem produces a full-length file of silence.
