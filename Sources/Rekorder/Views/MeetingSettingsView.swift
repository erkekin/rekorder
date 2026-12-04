import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MeetingSettingsView: View {
    @ObservedObject var settings: RecordingSettings
    @ObservedObject var meetingDetector: MeetingDetector

    private let silenceLimits: [Double] = [30, 60, 120, 300, 600, 0]

    var body: some View {
        Form {
            Section("Detection") {
                Toggle("Offer to record when a meeting app starts using the microphone", isOn: $settings.autoDetectMeetings)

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

            Section("Meeting Apps") {
                ForEach(settings.meetingApps) { app in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(app.name)
                            Text(app.bundleIDPrefix)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            settings.meetingApps.removeAll { $0.id == app.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Stop treating \(app.name) as a meeting app")
                    }
                }

                HStack {
                    Menu("Add App Using the Microphone") {
                        ForEach(micCandidates) { candidate in
                            Button(candidate.name) {
                                add(candidate)
                            }
                        }
                    }
                    .disabled(micCandidates.isEmpty)
                    .fixedSize()

                    Button("Choose App…") {
                        pickApplication()
                    }

                    Spacer()

                    Button("Restore Defaults") {
                        settings.meetingApps = MeetingApp.defaults
                    }
                    .disabled(settings.meetingApps == MeetingApp.defaults)
                }
                Text("A meeting is detected when one of these apps opens the microphone. Browsers count for any microphone use, not only calls.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var micCandidates: [MeetingApp] {
        var seen = Set<String>()
        return meetingDetector.micClients
            .filter { !$0.bundleID.isEmpty && settings.meetingAppName(forBundleID: $0.bundleID) == nil }
            .map(Self.suggestedApp(for:))
            .filter { seen.insert($0.bundleIDPrefix).inserted }
    }

    private static func suggestedApp(for client: MicClient) -> MeetingApp {
        let owner = NSWorkspace.shared.runningApplications
            .filter { app in
                guard app.activationPolicy == .regular, let id = app.bundleIdentifier, !id.isEmpty else { return false }
                return client.bundleID.hasPrefix(id)
            }
            .min { ($0.bundleIdentifier ?? "").count < ($1.bundleIdentifier ?? "").count }

        if let owner, let id = owner.bundleIdentifier {
            return MeetingApp(bundleIDPrefix: id, name: owner.localizedName ?? id)
        }
        return MeetingApp(bundleIDPrefix: client.bundleID, name: client.name)
    }

    private func add(_ app: MeetingApp) {
        guard !app.bundleIDPrefix.isEmpty,
              !settings.meetingApps.contains(where: { $0.bundleIDPrefix == app.bundleIDPrefix }) else { return }
        settings.meetingApps.append(app)
    }

    private func pickApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = "Add"

        guard panel.runModal() == .OK, let url = panel.url,
              let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        add(MeetingApp(bundleIDPrefix: bundleID, name: name))
    }
}
