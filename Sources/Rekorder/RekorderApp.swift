import SwiftUI
import AppKit
import CoreSpotlight

@MainActor
final class RekorderAppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: RekorderAppDelegate?

    let settings = RecordingSettings()
    let deviceMonitor = AudioDeviceMonitor()
    let audioPlayer = AudioPlayerManager()
    lazy var coordinator = RecordingCoordinator(settings: settings, deviceMonitor: deviceMonitor)
    lazy var meetingDetector = MeetingDetector(settings: settings)
    private var autoRecord: AutoRecordController?
    private var remoteControl: RemoteControl?
    private var panelController: ControlCenterPanelController?
    private var widgetSync: WidgetSyncController?

    override init() {
        super.init()
        Self.shared = self
    }

    func openRecordingsFromIntent() {
        panelController?.openRecordingsWindow()
    }

    func openSettingsFromIntent() {
        panelController?.openSettingsWindow()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let panelController = ControlCenterPanelController(
            coordinator: coordinator,
            settings: settings,
            deviceMonitor: deviceMonitor,
            meetingDetector: meetingDetector,
            audioPlayer: audioPlayer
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
        widgetSync = WidgetSyncController(
            coordinator: coordinator,
            settings: settings,
            meetingDetector: meetingDetector,
            audioPlayer: audioPlayer
        )

        RekorderShortcuts.updateAppShortcutParameters()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "rekorder" {
            handleDeepLink(url)
        }
    }

    func application(
        _ application: NSApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        if userActivity.activityType == CSSearchableItemActionType,
           let path = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String {
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: url.path) {
                audioPlayer.togglePlay(url: url)
                return true
            }
        }
        return false
    }

    private func handleDeepLink(_ url: URL) {
        let action = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
        switch action {
        case "toggle":
            coordinator.toggleRecording()
        case "start":
            Task { await coordinator.startRecording() }
        case "stop":
            coordinator.stopRecording()
        case "pause":
            coordinator.togglePause()
        case "toggle-playback":
            if let url = audioPlayer.currentURL {
                audioPlayer.togglePlay(url: url)
            }
        case "stop-playback":
            audioPlayer.stop()
        case "recordings":
            panelController?.openRecordingsWindow()
        case "settings":
            panelController?.openSettingsWindow()
        case "open", "":
            panelController?.showPanel()
        default:
            break
        }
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
