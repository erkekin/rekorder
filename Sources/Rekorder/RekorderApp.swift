import SwiftUI
import AppKit

@MainActor
final class RekorderAppDelegate: NSObject, NSApplicationDelegate {
    let settings = RecordingSettings()
    let deviceMonitor = AudioDeviceMonitor()
    lazy var coordinator = RecordingCoordinator(settings: settings, deviceMonitor: deviceMonitor)
    lazy var meetingDetector = MeetingDetector(settings: settings)
    private var autoRecord: AutoRecordController?
    private var remoteControl: RemoteControl?
    private var panelController: ControlCenterPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let panelController = ControlCenterPanelController(
            coordinator: coordinator,
            settings: settings,
            deviceMonitor: deviceMonitor,
            meetingDetector: meetingDetector
        )
        self.panelController = panelController

        autoRecord = AutoRecordController(
            detector: meetingDetector,
            coordinator: coordinator,
            settings: settings,
            anchorRectProvider: { [weak panelController] in
                panelController?.statusItemScreenRect
            }
        )
        remoteControl = RemoteControl(
            coordinator: coordinator,
            detector: meetingDetector
        )
    }
}

@main
struct RekorderApp: App {
    @NSApplicationDelegateAdaptor(RekorderAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(
                settings: appDelegate.settings,
                meetingDetector: appDelegate.meetingDetector
            )
        }
    }
}
