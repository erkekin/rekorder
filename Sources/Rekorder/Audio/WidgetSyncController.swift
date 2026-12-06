import Foundation
import Combine
import WidgetKit
import RekorderCore

@MainActor
final class WidgetSyncController {
    private let coordinator: RecordingCoordinator
    private let settings: RecordingSettings
    private let meetingDetector: MeetingDetector
    private let audioPlayer: AudioPlayerManager
    private var cancellables = Set<AnyCancellable>()
    private var lastIndexedRecordingIDs: [URL] = []

    init(
        coordinator: RecordingCoordinator,
        settings: RecordingSettings,
        meetingDetector: MeetingDetector,
        audioPlayer: AudioPlayerManager
    ) {
        self.coordinator = coordinator
        self.settings = settings
        self.meetingDetector = meetingDetector
        self.audioPlayer = audioPlayer

        coordinator.$state
            .sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &cancellables)

        coordinator.$recordings
            .sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &cancellables)

        settings.$recordSystemAudio
            .sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &cancellables)

        settings.$recordMicrophone
            .sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &cancellables)

        meetingDetector.$activeMeeting
            .removeDuplicates()
            .sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &cancellables)

        audioPlayer.$currentURL
            .removeDuplicates()
            .sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &cancellables)

        audioPlayer.$isPlaying
            .removeDuplicates()
            .sink { [weak self] _ in self?.scheduleSync() }
            .store(in: &cancellables)

        sync()
    }

    /// Runs on the next main-actor turn so `@Published` properties have finished their `willSet` -> `didSet` transition.
    private func scheduleSync() {
        Task { @MainActor [weak self] in
            self?.sync()
        }
    }

    func sync() {
        let widgetState: WidgetSnapshot.RecorderState
        let timerOrigin: Date?
        switch coordinator.state {
        case .idle:
            widgetState = .idle
            timerOrigin = nil
        case .recording:
            widgetState = .recording
            timerOrigin = Date().addingTimeInterval(-coordinator.elapsedTime)
        case .paused:
            widgetState = .paused
            timerOrigin = nil
        }

        let recent = coordinator.recordings.prefix(3).map { item in
            WidgetRecordingSummary(
                name: item.name,
                path: item.url.path,
                duration: item.duration,
                createdAt: item.createdAt
            )
        }

        let snapshot = WidgetSnapshot(
            state: widgetState,
            timerOriginDate: timerOrigin,
            elapsedTime: coordinator.elapsedTime,
            recordSystemAudio: settings.recordSystemAudio,
            recordMicrophone: settings.recordMicrophone,
            activeMeeting: meetingDetector.activeMeeting?.appName,
            playingRecordingName: audioPlayer.currentURL?.deletingPathExtension().lastPathComponent,
            isPlayingAudio: audioPlayer.isPlaying,
            recentRecordings: recent,
            updatedAt: Date()
        )

        WidgetStateStore.save(snapshot)
        if Bundle.main.bundleURL.pathExtension == "app" {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetStateStore.widgetKind)
        }

        let currentIDs = coordinator.recordings.map(\.url)
        if !currentIDs.isEmpty && currentIDs != lastIndexedRecordingIDs {
            lastIndexedRecordingIDs = currentIDs
            SpotlightRecordingIndexer.index(coordinator.recordings)
        }
    }
}
