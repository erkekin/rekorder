import AppKit
import AppIntents
import CoreSpotlight
import Foundation
import UniformTypeIdentifiers
import RekorderCore

// MARK: - Recording Entity for Shortcuts & Spotlight

struct RecordingAppEntity: IndexedEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Recording"
    static var defaultQuery = RecordingEntityQuery()

    let id: String

    @Property(title: "Name")
    var name: String

    @Property(title: "Duration (Seconds)")
    var durationSeconds: Double

    @Property(title: "Created At")
    var createdAt: Date

    @Property(title: "File Path")
    var filePath: String

    @Property(title: "Audio File")
    var audioFile: IntentFile

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(RekorderCommand.formatDuration(durationSeconds))",
            image: .init(systemName: "waveform")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let url = URL(fileURLWithPath: filePath)
        let contentType = UTType(filenameExtension: url.pathExtension) ?? .audio
        let attributes = CSSearchableItemAttributeSet(contentType: contentType)
        attributes.title = name
        attributes.displayName = name
        attributes.contentDescription = "Audio recording • \(RekorderCommand.formatDuration(durationSeconds))"
        attributes.contentCreationDate = createdAt
        attributes.duration = NSNumber(value: durationSeconds)
        attributes.contentURL = url
        attributes.path = filePath
        attributes.keywords = ["recording", "audio", "rekorder", name]
        return attributes
    }

    init(file: RecordingFile) {
        self.id = file.url.path
        self.name = file.name
        self.durationSeconds = file.duration
        self.createdAt = file.createdAt
        self.filePath = file.url.path
        let contentType = UTType(filenameExtension: file.url.pathExtension) ?? .audio
        self.audioFile = IntentFile(
            fileURL: file.url,
            filename: file.url.lastPathComponent,
            type: contentType
        )
    }

    init(item: RecordingItem) {
        self.id = item.url.path
        self.name = item.name
        self.durationSeconds = item.duration
        self.createdAt = item.createdAt
        self.filePath = item.url.path
        let contentType = UTType(filenameExtension: item.url.pathExtension) ?? .audio
        self.audioFile = IntentFile(
            fileURL: item.url,
            filename: item.url.lastPathComponent,
            type: contentType
        )
    }
}

struct RecordingEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [RecordingAppEntity] {
        let idSet = Set(identifiers)
        let files = RecordingLibrary.files(in: RekorderDefaults.outputDirectoryConfiguredInApp())
        return files.filter { idSet.contains($0.url.path) }.map(RecordingAppEntity.init(file:))
    }

    func entities(matching string: String) async throws -> [RecordingAppEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = RecordingLibrary.files(in: RekorderDefaults.outputDirectoryConfiguredInApp())
        if query.isEmpty {
            return files.prefix(20).map(RecordingAppEntity.init(file:))
        }
        return files
            .filter { $0.name.localizedCaseInsensitiveContains(query) }
            .prefix(20)
            .map(RecordingAppEntity.init(file:))
    }

    func suggestedEntities() async throws -> [RecordingAppEntity] {
        let files = RecordingLibrary.files(in: RekorderDefaults.outputDirectoryConfiguredInApp())
        return files.prefix(20).map(RecordingAppEntity.init(file:))
    }
}

enum SpotlightRecordingIndexer {
    static func index(_ items: [RecordingItem]) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let entities = items.prefix(100).map(RecordingAppEntity.init(item:))
        Task.detached(priority: .utility) {
            let index = CSSearchableIndex.default()
            do {
                try await index.deleteAllSearchableItems()
                guard !entities.isEmpty else { return }

                // Index as both AppEntities (for Spotlight App Scope & Shortcuts)
                // and CSSearchableItems with contentURL (for inline Quick Look audio playback).
                try await index.indexAppEntities(entities)
                let searchableItems = entities.map { entity -> CSSearchableItem in
                    let item = CSSearchableItem(
                        uniqueIdentifier: entity.id,
                        domainIdentifier: "com.rekorder.macapp.recordings",
                        attributeSet: entity.attributeSet
                    )
                    item.associateAppEntity(entity)
                    return item
                }
                try await index.indexSearchableItems(searchableItems)
                NSLog("Rekorder: indexed %d recordings for Spotlight", entities.count)
            } catch {
                NSLog("Rekorder: Spotlight indexing failed: %@", error.localizedDescription)
            }
        }
    }
}

// MARK: - AppEnums for Shortcuts Parameters

enum RecordingFormatAppEnum: String, AppEnum {
    case m4a
    case wav

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Audio Format"
    static var caseDisplayRepresentations: [RecordingFormatAppEnum: DisplayRepresentation] = [
        .m4a: DisplayRepresentation(title: "M4A (AAC)"),
        .wav: DisplayRepresentation(title: "WAV (Lossless)")
    ]

    var recordingFormat: RecordingFormat {
        switch self {
        case .m4a: return .m4a
        case .wav: return .wav
        }
    }
}

enum RecordingTrackModeAppEnum: String, AppEnum {
    case merged
    case separate
    case both

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Track Output"
    static var caseDisplayRepresentations: [RecordingTrackModeAppEnum: DisplayRepresentation] = [
        .merged: DisplayRepresentation(title: "Merged (Single File)"),
        .separate: DisplayRepresentation(title: "Separate Files"),
        .both: DisplayRepresentation(title: "Merged + Separate")
    ]

    var trackMode: TrackMode {
        switch self {
        case .merged: return .merged
        case .separate: return .separate
        case .both: return .both
        }
    }
}

// MARK: - Step 1: Recording Control & Status Intents

struct StartRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Recording"
    static var description = IntentDescription(
        "Starts capturing audio with Rekorder. Optionally override System Audio, Microphone, format, or track mode.",
        categoryName: "Recording"
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "System Audio")
    var recordSystemAudio: Bool?

    @Parameter(title: "Microphone")
    var recordMicrophone: Bool?

    @Parameter(title: "Audio Format")
    var format: RecordingFormatAppEnum?

    @Parameter(title: "Track Output")
    var trackMode: RecordingTrackModeAppEnum?

    static var parameterSummary: some ParameterSummary {
        Summary("Start recording") {
            \.$recordSystemAudio
            \.$recordMicrophone
            \.$format
            \.$trackMode
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let delegate = RekorderAppDelegate.shared else {
            return .result(dialog: "Rekorder is not ready yet.")
        }
        let coordinator = delegate.coordinator
        let settings = delegate.settings

        switch coordinator.state {
        case .recording:
            return .result(dialog: "Rekorder is already recording.")
        case .paused:
            coordinator.resumeRecording()
            return .result(dialog: "Resumed recording.")
        case .idle:
            if let recordSystemAudio { settings.recordSystemAudio = recordSystemAudio }
            if let recordMicrophone { settings.recordMicrophone = recordMicrophone }
            if let format { settings.format = format.recordingFormat }
            if let trackMode { settings.trackMode = trackMode.trackMode }

            await coordinator.startRecording()
            if coordinator.state == .recording {
                return .result(dialog: "Recording started.")
            }
            let message = coordinator.errorMessage ?? "Could not start recording."
            return .result(dialog: "\(message)")
        }
    }
}

struct StopRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Recording"
    static var description = IntentDescription(
        "Stops the current Rekorder audio recording and returns the saved audio file.",
        categoryName: "Recording"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile?> & ProvidesDialog {
        guard let delegate = RekorderAppDelegate.shared else {
            return .result(value: nil, dialog: "Rekorder is not ready yet.")
        }
        let coordinator = delegate.coordinator
        guard coordinator.state != .idle else {
            return .result(value: nil, dialog: "Rekorder is not recording.")
        }

        coordinator.stopRecording()

        if let url = coordinator.lastSavedURL {
            let contentType = UTType(filenameExtension: url.pathExtension) ?? .audio
            let file = IntentFile(fileURL: url, filename: url.lastPathComponent, type: contentType)
            return .result(value: file, dialog: "Saved \(url.lastPathComponent).")
        }
        return .result(value: nil, dialog: "Recording stopped.")
    }
}

struct ToggleRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Recording"
    static var description = IntentDescription(
        "Starts recording if idle, or stops the current recording.",
        categoryName: "Recording"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let delegate = RekorderAppDelegate.shared else {
            return .result(dialog: "Rekorder is not ready yet.")
        }
        let coordinator = delegate.coordinator
        if coordinator.state == .idle {
            await coordinator.startRecording()
            if coordinator.state == .recording {
                return .result(dialog: "Recording started.")
            }
            let message = coordinator.errorMessage ?? "Could not start recording."
            return .result(dialog: "\(message)")
        } else {
            coordinator.stopRecording()
            return .result(dialog: "Recording stopped.")
        }
    }
}

struct PauseRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Pause or Resume Recording"
    static var description = IntentDescription(
        "Pauses an active recording or resumes a paused recording.",
        categoryName: "Recording"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let delegate = RekorderAppDelegate.shared else {
            return .result(dialog: "Rekorder is not ready yet.")
        }
        let coordinator = delegate.coordinator
        switch coordinator.state {
        case .idle:
            return .result(dialog: "Rekorder is not recording.")
        case .recording:
            coordinator.pauseRecording()
            return .result(dialog: "Recording paused.")
        case .paused:
            coordinator.resumeRecording()
            return .result(dialog: "Recording resumed.")
        }
    }
}

struct GetRecordingStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Recording Status"
    static var description = IntentDescription(
        "Returns Rekorder's current status (idle, recording, or paused), elapsed time, and active meeting.",
        categoryName: "Recording"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let delegate = RekorderAppDelegate.shared else {
            return .result(value: "idle", dialog: "Rekorder is not ready yet.")
        }
        let coordinator = delegate.coordinator
        let meetingSuffix = delegate.meetingDetector.activeMeeting.map { " (\($0.appName))" } ?? ""

        switch coordinator.state {
        case .idle:
            return .result(value: "idle", dialog: "Rekorder is idle\(meetingSuffix).")
        case .recording:
            let duration = RekorderCommand.formatDuration(coordinator.elapsedTime)
            return .result(value: "recording", dialog: "Recording (\(duration))\(meetingSuffix).")
        case .paused:
            let duration = RekorderCommand.formatDuration(coordinator.elapsedTime)
            return .result(value: "paused", dialog: "Paused (\(duration))\(meetingSuffix).")
        }
    }
}

struct SetRecordingOptionsIntent: AppIntent {
    static var title: LocalizedStringResource = "Configure Rekorder"
    static var description = IntentDescription(
        "Enable or disable System Audio, Microphone, or automatic meeting detection.",
        categoryName: "Settings"
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "System Audio")
    var recordSystemAudio: Bool?

    @Parameter(title: "Microphone")
    var recordMicrophone: Bool?

    @Parameter(title: "Detect Meetings")
    var detectMeetings: Bool?

    static var parameterSummary: some ParameterSummary {
        Summary("Configure Rekorder") {
            \.$recordSystemAudio
            \.$recordMicrophone
            \.$detectMeetings
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let delegate = RekorderAppDelegate.shared else {
            return .result(dialog: "Rekorder is not ready yet.")
        }
        let settings = delegate.settings
        let isIdle = delegate.coordinator.state == .idle

        if isIdle {
            if let recordSystemAudio { settings.recordSystemAudio = recordSystemAudio }
            if let recordMicrophone { settings.recordMicrophone = recordMicrophone }
        }
        if let detectMeetings { settings.autoDetectMeetings = detectMeetings }

        if !isIdle && (recordSystemAudio != nil || recordMicrophone != nil) {
            return .result(dialog: "Updated meeting detection. Stop recording to change audio sources.")
        }
        return .result(dialog: "Rekorder settings updated.")
    }
}

struct OpenRecordingsIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Recordings"
    static var description = IntentDescription(
        "Opens the Rekorder Recordings Manager window.",
        categoryName: "Library"
    )
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        RekorderAppDelegate.shared?.openRecordingsFromIntent()
        return .result()
    }
}

struct OpenRecordingIntent: OpenIntent {
    static var title: LocalizedStringResource = "Open Recording"
    static var description = IntentDescription(
        "Plays a recording from Rekorder.",
        categoryName: "Library"
    )

    @Parameter(title: "Recording")
    var target: RecordingAppEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        let url = URL(fileURLWithPath: target.filePath)
        if FileManager.default.fileExists(atPath: url.path) {
            RekorderAppDelegate.shared?.audioPlayer.togglePlay(url: url)
        } else {
            RekorderAppDelegate.shared?.openRecordingsFromIntent()
        }
        return .result()
    }
}

struct PlayRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Play Recording"
    static var description = IntentDescription(
        "Plays or pauses a Rekorder audio recording directly in the background.",
        categoryName: "Library"
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Recording")
    var recording: RecordingAppEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$recording)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let delegate = RekorderAppDelegate.shared else {
            return .result(dialog: "Rekorder is not ready yet.")
        }
        let url = URL(fileURLWithPath: recording.filePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .result(dialog: "Recording file not found.")
        }
        delegate.audioPlayer.togglePlay(url: url)
        return .result(
            dialog: delegate.audioPlayer.isPlaying
                ? "Playing \(recording.name)."
                : "Paused \(recording.name)."
        )
    }
}

struct StopPlaybackIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Playback"
    static var description = IntentDescription(
        "Stops any currently playing Rekorder audio recording.",
        categoryName: "Library"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let delegate = RekorderAppDelegate.shared else {
            return .result(dialog: "Rekorder is not ready yet.")
        }
        guard delegate.audioPlayer.currentURL != nil else {
            return .result(dialog: "Nothing is playing.")
        }
        delegate.audioPlayer.stop()
        return .result(dialog: "Playback stopped.")
    }
}

struct PlayLatestRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Play Latest Recording"
    static var description = IntentDescription(
        "Plays your most recent Rekorder audio recording.",
        categoryName: "Library"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let delegate = RekorderAppDelegate.shared else {
            return .result(dialog: "Rekorder is not ready yet.")
        }
        let files = RecordingLibrary.files(in: RekorderDefaults.outputDirectoryConfiguredInApp())
        guard let latest = files.first else {
            return .result(dialog: "You don't have any recordings yet.")
        }
        delegate.audioPlayer.togglePlay(url: latest.url)
        return .result(
            dialog: delegate.audioPlayer.isPlaying
                ? "Playing \(latest.name)."
                : "Paused \(latest.name)."
        )
    }
}

struct GetLatestRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Latest Recording"
    static var description = IntentDescription(
        "Returns the most recent recording from your Rekorder library, including its audio file and metadata.",
        categoryName: "Library"
    )
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ReturnsValue<RecordingAppEntity?> & ProvidesDialog {
        let files = RecordingLibrary.files(in: RekorderDefaults.outputDirectoryConfiguredInApp())
        guard let latest = files.first else {
            return .result(value: nil, dialog: "No recordings found.")
        }
        let entity = RecordingAppEntity(file: latest)
        return .result(
            value: entity,
            dialog: "Latest recording: \(latest.name) (\(RekorderCommand.formatDuration(latest.duration)))."
        )
    }
}

struct ListRecordingsIntent: AppIntent {
    static var title: LocalizedStringResource = "List Recordings"
    static var description = IntentDescription(
        "Returns your most recent recordings from Rekorder.",
        categoryName: "Library"
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Limit", default: 5)
    var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Get latest \(\.$limit) recordings")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[RecordingAppEntity]> & ProvidesDialog {
        let count = max(1, min(limit, 50))
        let files = RecordingLibrary.files(in: RekorderDefaults.outputDirectoryConfiguredInApp())
        let entities = files.prefix(count).map(RecordingAppEntity.init(file:))
        return .result(
            value: entities,
            dialog: entities.isEmpty ? "No recordings found." : "Found \(entities.count) recordings."
        )
    }
}

struct OpenRecordingsFolderIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Recordings Folder"
    static var description = IntentDescription(
        "Opens Rekorder's recordings folder in Finder.",
        categoryName: "Library"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        let url = RekorderAppDelegate.shared?.settings.outputDirectoryURL ?? RekorderDefaults.outputDirectoryConfiguredInApp()
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
        return .result()
    }
}

struct OpenSettingsIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Rekorder Settings"
    static var description = IntentDescription(
        "Opens the Rekorder Settings window.",
        categoryName: "Settings"
    )
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        RekorderAppDelegate.shared?.openSettingsFromIntent()
        return .result()
    }
}

// MARK: - App Shortcuts (Spotlight & Siri)

struct RekorderShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor = .red

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartRecordingIntent(),
            phrases: [
                "Start recording in \(.applicationName)",
                "Start a recording in \(.applicationName)",
                "Record audio with \(.applicationName)",
                "Start \(.applicationName)"
            ],
            shortTitle: "Start Recording",
            systemImageName: "record.circle"
        )
        AppShortcut(
            intent: StopRecordingIntent(),
            phrases: [
                "Stop recording in \(.applicationName)",
                "Finish recording in \(.applicationName)",
                "Stop \(.applicationName)"
            ],
            shortTitle: "Stop Recording",
            systemImageName: "stop.circle"
        )
        AppShortcut(
            intent: PauseRecordingIntent(),
            phrases: [
                "Pause recording in \(.applicationName)",
                "Resume recording in \(.applicationName)",
                "Pause \(.applicationName)"
            ],
            shortTitle: "Pause Recording",
            systemImageName: "pause.circle"
        )
        AppShortcut(
            intent: GetRecordingStatusIntent(),
            phrases: [
                "Get \(.applicationName) status",
                "Check \(.applicationName) status",
                "Is \(.applicationName) recording"
            ],
            shortTitle: "Recording Status",
            systemImageName: "waveform"
        )
        AppShortcut(
            intent: PlayLatestRecordingIntent(),
            phrases: [
                "Play latest recording in \(.applicationName)",
                "Play my last recording in \(.applicationName)"
            ],
            shortTitle: "Play Latest",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: StopPlaybackIntent(),
            phrases: [
                "Stop playback in \(.applicationName)",
                "Stop playing in \(.applicationName)"
            ],
            shortTitle: "Stop Playback",
            systemImageName: "stop.fill"
        )
        AppShortcut(
            intent: OpenRecordingsIntent(),
            phrases: [
                "Open recordings in \(.applicationName)",
                "Show \(.applicationName) recordings"
            ],
            shortTitle: "Open Recordings",
            systemImageName: "waveform.and.magnifyingglass"
        )
    }
}
