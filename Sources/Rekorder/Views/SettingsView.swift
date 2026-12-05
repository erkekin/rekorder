import SwiftUI
import AppKit

struct SettingsView: View {
    private enum SettingsTab: String, CaseIterable, Identifiable {
        case recording = "Recording"
        case meetings = "Meetings"

        var id: String { rawValue }
    }

    @ObservedObject var settings: RecordingSettings
    @ObservedObject var meetingDetector: MeetingDetector
    @State private var selectedTab: SettingsTab = .recording

    private let sampleRates: [Double] = [44_100, 48_000]

    var body: some View {
        Group {
            switch selectedTab {
            case .recording:
                recordingTab
            case .meetings:
                MeetingSettingsView(settings: settings, meetingDetector: meetingDetector)
            }
        }
        .frame(width: 480, height: 540)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Settings Section", selection: $selectedTab) {
                    ForEach(SettingsTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
            }
        }
    }

    private var recordingTab: some View {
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
        }
        .formStyle(.grouped)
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
