import Foundation
import Combine

@MainActor
final class AutoRecordController: ObservableObject {
    private let coordinator: RecordingCoordinator
    private let settings: RecordingSettings
    private let prompt = MeetingPromptPanel()
    private var cancellables = Set<AnyCancellable>()

    init(detector: MeetingDetector, coordinator: RecordingCoordinator, settings: RecordingSettings) {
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
                if state != .idle {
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

    private func meetingChanged(to meeting: DetectedMeeting?) {
        prompt.close()
        guard let meeting, settings.autoDetectMeetings, coordinator.state == .idle else { return }

        prompt.show(
            appName: meeting.appName,
            onRecord: { [weak self] in
                self?.prompt.close()
                Task { await self?.coordinator.startRecording() }
            },
            onIgnore: { [weak self] in
                self?.prompt.close()
            }
        )
    }
}
