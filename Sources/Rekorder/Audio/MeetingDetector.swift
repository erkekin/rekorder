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

struct DetectedMeeting: Equatable {
    let appName: String
}

@MainActor
final class MeetingDetector: ObservableObject {
    @Published private(set) var micClients: [MicClient] = []
    @Published private(set) var activeMeeting: DetectedMeeting?

    private let settings: RecordingSettings
    private let startDelay: TimeInterval = 3
    private let endGracePeriod: TimeInterval = 5

    private var pollTimer: Timer?
    private var candidateSince: [String: Date] = [:]
    private var activeMeetingLastSeen = Date.distantPast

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
        updateActiveMeeting(appsOnMic: Set(clients.compactMap { settings.meetingAppName(forBundleID: $0.bundleID) }))
    }

    private func updateActiveMeeting(appsOnMic: Set<String>, now: Date = Date()) {
        candidateSince = candidateSince.filter { appsOnMic.contains($0.key) }
        for app in appsOnMic where candidateSince[app] == nil {
            candidateSince[app] = now
        }

        if let current = activeMeeting {
            if appsOnMic.contains(current.appName) {
                activeMeetingLastSeen = now
            } else if now.timeIntervalSince(activeMeetingLastSeen) >= endGracePeriod {
                activeMeeting = nil
            }
        }

        if activeMeeting == nil,
           let earliest = candidateSince.min(by: { $0.value < $1.value }),
           now.timeIntervalSince(earliest.value) >= startDelay {
            activeMeetingLastSeen = now
            activeMeeting = DetectedMeeting(appName: earliest.key)
        }
    }
}
