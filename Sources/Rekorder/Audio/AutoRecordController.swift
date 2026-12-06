import Foundation
import AppKit
import Combine

@MainActor
final class AutoRecordController: ObservableObject {
    private let detector: MeetingDetector
    private let coordinator: RecordingCoordinator
    private let settings: RecordingSettings
    private let prompt: MeetingPromptPanel
    private var cancellables = Set<AnyCancellable>()

    private var isAutoStarted = false
    private var autoStopTimer: Timer?

    init(
        detector: MeetingDetector,
        coordinator: RecordingCoordinator,
        settings: RecordingSettings,
        anchorRectProvider: (() -> NSRect?)? = nil
    ) {
        self.detector = detector
        self.coordinator = coordinator
        self.settings = settings
        self.prompt = MeetingPromptPanel(anchorRectProvider: anchorRectProvider)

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

        if settings.autoStartMeetingRecording {
            startAutoRecording(announcing: meeting)
            return
        }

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

    private func startAutoRecording(announcing meeting: DetectedMeeting? = nil) {
        prompt.close()
        Task {
            await coordinator.startRecording()
            guard coordinator.state == .recording else {
                showStartFailure()
                return
            }
            beginAutoStopWatch()
            if let meeting {
                showStartedNotice(for: meeting)
            }
        }
    }

    private func showStartedNotice(for meeting: DetectedMeeting) {
        prompt.show(
            MeetingPromptContent(
                systemImage: "record.circle.fill",
                title: "Recording started",
                subtitle: "\(meeting.appName) is using the microphone.",
                secondaryTitle: "OK",
                primaryTitle: "Stop",
                autoCloseAfter: 15
            ),
            onPrimary: { [weak self] in
                self?.prompt.close()
                self?.coordinator.stopRecording()
            },
            onSecondary: { [weak self] in
                self?.prompt.close()
            }
        )
    }

    private func showStartFailure() {
        guard let message = coordinator.errorMessage else { return }
        prompt.show(
            MeetingPromptContent(
                systemImage: "exclamationmark.triangle.fill",
                title: "Could not start recording",
                subtitle: message,
                secondaryTitle: "OK",
                primaryTitle: "Open Rekorder",
                autoCloseAfter: 30
            ),
            onPrimary: { [weak self] in
                self?.prompt.close()
                NSApp.activate(ignoringOtherApps: true)
            },
            onSecondary: { [weak self] in
                self?.prompt.close()
            }
        )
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

        let reason = AutoStopPolicy(silenceLimit: settings.autoStopSilenceSeconds).reason(
            now: Date(),
            meetingActive: detector.activeMeeting != nil,
            recordsSystemAudio: settings.recordSystemAudio,
            lastSoundDate: coordinator.lastSoundDate,
            lastSystemSoundDate: coordinator.lastSystemSoundDate
        )
        switch reason {
        case .meetingEnded:
            autoStop(reason: "The meeting app released the microphone.")
        case .silence(let limit):
            autoStop(reason: "No sound for \(Self.describe(seconds: limit)).")
        case nil:
            break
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
                    self?.revealInFinder(savedURL)
                }
            },
            onSecondary: { [weak self] in
                self?.prompt.close()
            }
        )
    }

    private func revealInFinder(_ url: URL) {
        NSApp.activate(ignoringOtherApps: true)
        Task {
            for _ in 0..<20 where !NSApp.isActive {
                try? await Task.sleep(for: .milliseconds(50))
            }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    static func describe(seconds: TimeInterval) -> String {
        if seconds < 60 {
            return "\(Int(seconds)) seconds"
        }
        let minutes = Int(seconds / 60)
        return minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }
}
