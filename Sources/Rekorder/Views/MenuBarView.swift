import SwiftUI

struct MenuBarView: View {
    @ObservedObject var coordinator: RecordingCoordinator
    @ObservedObject var settings: RecordingSettings
    @ObservedObject var meetingDetector: MeetingDetector
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle()
                    .fill(coordinator.state == .recording ? Color.red : (coordinator.state == .paused ? Color.orange : Color.secondary.opacity(0.4)))
                    .frame(width: 8, height: 8)
                Text(statusText)
                    .font(.subheadline.weight(.medium))
                Spacer()
                if coordinator.state != .idle {
                    Text(coordinator.formattedElapsedTime)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    coordinator.toggleRecording()
                } label: {
                    Label(
                        coordinator.state == .idle ? "Start Recording" : "Stop Recording",
                        systemImage: coordinator.state == .idle ? "record.circle" : "stop.circle.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(coordinator.state == .idle ? .red : .primary)
                .disabled(coordinator.state == .idle && !coordinator.canStartRecording)

                if coordinator.state != .idle {
                    Button {
                        coordinator.togglePause()
                    } label: {
                        Image(systemName: coordinator.state == .paused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(.bordered)
                }
            }

            Toggle("System Audio", isOn: $settings.recordSystemAudio)
                .disabled(coordinator.state != .idle)
            Toggle("Microphone", isOn: $settings.recordMicrophone)
                .disabled(coordinator.state != .idle)

            Divider()

            Toggle("Detect Meetings", isOn: $settings.autoDetectMeetings)
            if settings.autoDetectMeetings {
                Text(meetingDetector.activeMeeting.map { "Meeting detected: \($0.appName)" } ?? "Watching for meetings")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Button("Open Rekorder Window") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }

            Button("Open Recordings Manager") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "recordings")
            }

            Button("Open Recordings Folder") {
                coordinator.openOutputFolder()
            }

            Divider()

            Button("Quit Rekorder") {
                if coordinator.state != .idle {
                    coordinator.stopRecording()
                }
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(12)
        .frame(width: 240)
    }

    private var statusText: String {
        switch coordinator.state {
        case .idle: return "Ready"
        case .recording: return "Recording"
        case .paused: return "Paused"
        }
    }
}
