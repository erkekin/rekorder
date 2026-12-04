import Foundation
import AppKit
import Combine

@MainActor
final class AutoRecordController: ObservableObject {
    private let detector: MeetingDetector
    private let coordinator: RecordingCoordinator
    private let settings: RecordingSettings
    private let prompt = MeetingPromptPanel()
    private var cancellables = Set<AnyCancellable>()

    private let meetingEndedQuietPeriod: TimeInterval = 20
    private var isAutoStarted = false
    private var autoStopTimer: Timer?

    init(detector: MeetingDetector, coordinator: RecordingCoordinator, settings: RecordingSettings) {
        self.detector = detector
        self.coordinator = coordinator
        self.settings = settings

        detector.$activeMeeting
            .removeDuplicates()
            .sink { [weak self] meeting in
                self?.meetingChanged(to: meeting)
            }
            .store(in: &cancellables)

        coordinator.$state
            .sink { [weak self] state in
                if state == .idle {
                    self?.endAutoStopWatch()
                } else {
                    self?.prompt.close()
                }
            }
            .store(in: &cancellables)

        settings.$autoDetectMeetings
            .sink { [weak self] enabled in
                if !enabled {
                    self?.prompt.close()
                }
            }
            .store(in: &cancellables)
    }

    deinit {
        autoStopTimer?.invalidate()
    }

    private func meetingChanged(to meeting: DetectedMeeting?) {
        prompt.close()
        guard let meeting, settings.autoDetectMeetings, coordinator.state == .idle else { return }

        prompt.show(
            MeetingPromptContent(
                systemImage: "record.circle.fill",
                title: "\(meeting.appName) is using the microphone",
                subtitle: "Record this meeting?",
                secondaryTitle: "Ignore",
                primaryTitle: "Record"
            ),
            onPrimary: { [weak self] in
                self?.startAutoRecording()
            },
            onSecondary: { [weak self] in
                self?.prompt.close()
            }
        )
    }

    private func startAutoRecording() {
        prompt.close()
        Task {
            await coordinator.startRecording()
            guard coordinator.state == .recording else { return }
            beginAutoStopWatch()
        }
    }

    private func beginAutoStopWatch() {
        isAutoStarted = true
        autoStopTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAutoStop()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoStopTimer = timer
    }

    private func endAutoStopWatch() {
        isAutoStarted = false
        autoStopTimer?.invalidate()
        autoStopTimer = nil
    }

    private func evaluateAutoStop() {
        guard isAutoStarted, coordinator.state == .recording else { return }
        let now = Date()

        if detector.activeMeeting == nil {
            let lastSound = settings.recordSystemAudio ? coordinator.lastSystemSoundDate : coordinator.lastSoundDate
            if now.timeIntervalSince(lastSound) >= meetingEndedQuietPeriod {
                autoStop(reason: "The meeting app released the microphone.")
                return
            }
        }

        let silenceLimit = settings.autoStopSilenceSeconds
        if silenceLimit > 0, now.timeIntervalSince(coordinator.lastSoundDate) >= silenceLimit {
            autoStop(reason: "No sound for \(Self.describe(seconds: silenceLimit)).")
        }
    }

    private func autoStop(reason: String) {
        coordinator.stopRecording()
        let savedURL = coordinator.lastSavedURL

        prompt.show(
            MeetingPromptContent(
                systemImage: "stop.circle.fill",
                title: "Recording stopped",
                subtitle: reason,
                secondaryTitle: "OK",
                primaryTitle: "Show in Finder",
                autoCloseAfter: 15
            ),
            onPrimary: { [weak self] in
                self?.prompt.close()
                if let savedURL {
                    NSWorkspace.shared.activateFileViewerSelecting([savedURL])
                }
            },
            onSecondary: { [weak self] in
                self?.prompt.close()
            }
        )
    }

    static func describe(seconds: TimeInterval) -> String {
        if seconds < 60 {
            return "\(Int(seconds)) seconds"
        }
        let minutes = Int(seconds / 60)
        return minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }
}
