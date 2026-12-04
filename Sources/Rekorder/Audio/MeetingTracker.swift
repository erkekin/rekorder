import Foundation

struct DetectedMeeting: Equatable {
    let appName: String
}

struct MeetingTracker {
    var startDelay: TimeInterval = 3
    var endGracePeriod: TimeInterval = 5

    private(set) var activeMeeting: DetectedMeeting?
    private var candidateSince: [String: Date] = [:]
    private var activeMeetingLastSeen = Date.distantPast

    mutating func update(appsOnMic: Set<String>, now: Date) {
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
           let earliest = candidateSince.min(by: { ($0.value, $0.key) < ($1.value, $1.key) }),
           now.timeIntervalSince(earliest.value) >= startDelay {
            activeMeetingLastSeen = now
            activeMeeting = DetectedMeeting(appName: earliest.key)
        }
    }
}

enum AutoStopReason: Equatable {
    case meetingEnded
    case silence(TimeInterval)
}

struct AutoStopPolicy {
    var meetingEndedQuietPeriod: TimeInterval = 20
    var silenceLimit: TimeInterval

    func reason(
        now: Date,
        meetingActive: Bool,
        recordsSystemAudio: Bool,
        lastSoundDate: Date,
        lastSystemSoundDate: Date
    ) -> AutoStopReason? {
        if !meetingActive {
            let lastSound = recordsSystemAudio ? lastSystemSoundDate : lastSoundDate
            if now.timeIntervalSince(lastSound) >= meetingEndedQuietPeriod {
                return .meetingEnded
            }
        }
        if silenceLimit > 0, now.timeIntervalSince(lastSoundDate) >= silenceLimit {
            return .silence(silenceLimit)
        }
        return nil
    }
}

extension Array where Element == MeetingApp {
    func name(forBundleID bundleID: String) -> String? {
        first { !$0.bundleIDPrefix.isEmpty && bundleID.hasPrefix($0.bundleIDPrefix) }?.name
    }
}
