import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject var settings: RecordingSettings

    private let sampleRates: [Double] = [44_100, 48_000]
    private let silenceLimits: [Double] = [30, 60, 120, 300, 600, 0]

    var body: some View {
        Form {
            Section("Storage") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Save Location")
                        Text(displayPath(settings.outputDirectoryURL))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("Choose…") {
                        pickOutputDirectory()
                    }
                }

                Toggle("Organize recordings into date folders (YYYY-MM-DD)", isOn: $settings.organizeByDate)
            }

            Section("Audio Format") {
                Picker("Format", selection: $settings.format) {
                    ForEach(RecordingFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }

                Picker("Sample Rate", selection: $settings.sampleRate) {
                    ForEach(sampleRates, id: \.self) { rate in
                        Text("\(String(format: "%.1f", rate / 1000)) kHz").tag(rate)
                    }
                }

                Picker("System + Mic Mode", selection: $settings.trackMode) {
                    ForEach(TrackMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Text(settings.trackMode.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("AirPods & Bluetooth") {
                Toggle("Prefer Mac's built-in mic when listening on AirPods", isOn: $settings.preferNonBluetoothMicForAirPods)
                Text("Prevents macOS from switching AirPods into low-bandwidth hands-free mode when both System Audio and Microphone are enabled.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Meetings") {
                Toggle("Offer to record when a meeting app starts using the microphone", isOn: $settings.autoDetectMeetings)
                Text("Shows a prompt when Zoom, Teams, Slack, Webex, FaceTime or a browser opens the microphone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Start recording immediately, without asking", isOn: $settings.autoStartMeetingRecording)
                    .disabled(!settings.autoDetectMeetings)

                Picker("Stop after silence of", selection: $settings.autoStopSilenceSeconds) {
                    ForEach(silenceLimits, id: \.self) { seconds in
                        Text(seconds == 0 ? "Never" : AutoRecordController.describe(seconds: seconds)).tag(seconds)
                    }
                }
                Text("Applies to recordings started from the prompt. They also stop once the meeting app has released the microphone and system audio has been quiet for 20 seconds.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 720)
    }

    private func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if url.path.hasPrefix(home) {
            return "~" + url.path.dropFirst(home.count)
        }
        return url.path
    }

    private func pickOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = settings.outputDirectoryURL
        panel.prompt = "Select Folder"

        if panel.runModal() == .OK, let url = panel.url {
            settings.outputDirectoryURL = url
        }
    }
}
