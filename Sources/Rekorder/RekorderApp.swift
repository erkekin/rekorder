import SwiftUI
import AppKit

@main
struct RekorderApp: App {
    @StateObject private var settings: RecordingSettings
    @StateObject private var deviceMonitor: AudioDeviceMonitor
    @StateObject private var coordinator: RecordingCoordinator
    @StateObject private var meetingDetector: MeetingDetector
    @StateObject private var autoRecord: AutoRecordController
    @StateObject private var remoteControl: RemoteControl

    init() {
        let settings = RecordingSettings()
        let monitor = AudioDeviceMonitor()
        let coordinator = RecordingCoordinator(settings: settings, deviceMonitor: monitor)
        let detector = MeetingDetector(settings: settings)

        _settings = StateObject(wrappedValue: settings)
        _deviceMonitor = StateObject(wrappedValue: monitor)
        _coordinator = StateObject(wrappedValue: coordinator)
        _meetingDetector = StateObject(wrappedValue: detector)
        _autoRecord = StateObject(wrappedValue: AutoRecordController(
            detector: detector,
            coordinator: coordinator,
            settings: settings
        ))
        _remoteControl = StateObject(wrappedValue: RemoteControl(coordinator: coordinator, detector: detector))

        // Run as a menu bar agent without a Dock icon
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        Window("Recordings", id: "recordings") {
            RecordingsLibraryView(coordinator: coordinator)
        }
        .defaultSize(width: 560, height: 440)

        Settings {
            SettingsView(settings: settings, meetingDetector: meetingDetector)
        }

        MenuBarExtra {
            MenuBarView(
                coordinator: coordinator,
                settings: settings,
                deviceMonitor: deviceMonitor,
                meetingDetector: meetingDetector
            )
        } label: {
            if coordinator.state == .recording {
                HStack(spacing: 4) {
                    Image(systemName: "record.circle.fill")
                    Text(coordinator.formattedElapsedTime)
                        .monospacedDigit()
                }
            } else if coordinator.state == .paused {
                Image(systemName: "pause.circle.fill")
            } else {
                Image(systemName: "waveform.circle")
            }
        }
        .menuBarExtraStyle(.window)
    }
}
