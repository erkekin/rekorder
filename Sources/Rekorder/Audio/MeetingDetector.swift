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

    private var pollTimer: Timer?

    init() {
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
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName
                ?? (bundleID.isEmpty ? "PID \(pid)" : bundleID)
            return MicClient(id: processID, pid: pid, bundleID: bundleID, name: name)
        }
        if clients != micClients {
            micClients = clients
        }
    }
}
