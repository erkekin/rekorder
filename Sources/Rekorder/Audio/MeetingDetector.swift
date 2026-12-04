import Foundation
import CoreAudio
import AppKit

struct MicClient: Identifiable, Hashable {
    let id: AudioObjectID
    let pid: pid_t
    let bundleID: String
    let name: String

    var label: String {
        bundleID.isEmpty ? name : "\(name) (\(bundleID))"
    }
}

@MainActor
final class MeetingDetector: ObservableObject {
    @Published private(set) var micClients: [MicClient] = []
    @Published private(set) var activeMeeting: DetectedMeeting?

    private let settings: RecordingSettings
    private var tracker = MeetingTracker()
    private var pollTimer: Timer?

    init(settings: RecordingSettings) {
        self.settings = settings
        refresh()

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    deinit {
        pollTimer?.invalidate()
    }

    private func refresh() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let clients: [MicClient] = CoreAudioHelpers.getProcessObjectIDs().compactMap { processID in
            guard CoreAudioHelpers.processIsRunningInput(processID),
                  let pid = CoreAudioHelpers.processPID(for: processID),
                  pid != ownPID else { return nil }
            let bundleID = CoreAudioHelpers.processBundleID(for: processID) ?? ""
            let name = settings.meetingAppName(forBundleID: bundleID)
                ?? NSRunningApplication(processIdentifier: pid)?.localizedName
                ?? (bundleID.isEmpty ? "PID \(pid)" : bundleID)
            return MicClient(id: processID, pid: pid, bundleID: bundleID, name: name)
        }
        if clients != micClients {
            micClients = clients
        }

        tracker.update(
            appsOnMic: Set(clients.compactMap { settings.meetingAppName(forBundleID: $0.bundleID) }),
            now: Date()
        )
        if tracker.activeMeeting != activeMeeting {
            activeMeeting = tracker.activeMeeting
        }
    }
}
