import SwiftUI
import AppKit

struct MenuBarView: View {
    @ObservedObject var coordinator: RecordingCoordinator
    @ObservedObject var settings: RecordingSettings
    @ObservedObject var deviceMonitor: AudioDeviceMonitor
    @ObservedObject var meetingDetector: MeetingDetector
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            MainRecorderView(
                coordinator: coordinator,
                settings: settings,
                deviceMonitor: deviceMonitor,
                meetingDetector: meetingDetector
            )

            Divider()

            footerBar
        }
        .frame(width: 360)
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)

            Text("Rekorder")
                .font(.headline)

            Text(statusText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                openWindow(id: "recordings")
                activateApp()
            } label: {
                Image(systemName: "waveform.and.magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Recordings Manager")

            Button {
                openSettings()
                activateApp()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            Toggle("Detect Meetings", isOn: $settings.autoDetectMeetings)
                .toggleStyle(.checkbox)
                .controlSize(.small)

            Spacer()

            Button {
                coordinator.openOutputFolder()
            } label: {
                Label("Folder", systemImage: "folder")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help("Open Recordings Folder")

            Button {
                if coordinator.state != .idle {
                    coordinator.stopRecording()
                }
                NSApp.terminate(nil)
            } label: {
                Text("Quit")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("q")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var statusColor: Color {
        switch coordinator.state {
        case .idle: return .secondary.opacity(0.45)
        case .recording: return .red
        case .paused: return .orange
        }
    }

    private var statusText: String {
        switch coordinator.state {
        case .idle: return "Ready"
        case .recording: return "Recording"
        case .paused: return "Paused"
        }
    }

    private func activateApp() {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
