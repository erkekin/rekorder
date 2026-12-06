import Foundation

public struct WidgetRecordingSummary: Codable, Equatable, Sendable, Identifiable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let duration: TimeInterval
    public let createdAt: Date

    public init(name: String, path: String, duration: TimeInterval, createdAt: Date) {
        self.name = name
        self.path = path
        self.duration = duration
        self.createdAt = createdAt
    }
}

public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public enum RecorderState: String, Codable, Sendable {
        case idle
        case recording
        case paused
    }

    public let state: RecorderState
    /// Effective start timestamp (`Date() - elapsed`) when `.recording`, so SwiftUI `.timer` counts live.
    public let timerOriginDate: Date?
    public let elapsedTime: TimeInterval
    public let recordSystemAudio: Bool
    public let recordMicrophone: Bool
    public let activeMeeting: String?
    public let playingRecordingName: String?
    public let isPlayingAudio: Bool
    public let recentRecordings: [WidgetRecordingSummary]
    public let updatedAt: Date

    public init(
        state: RecorderState = .idle,
        timerOriginDate: Date? = nil,
        elapsedTime: TimeInterval = 0,
        recordSystemAudio: Bool = true,
        recordMicrophone: Bool = true,
        activeMeeting: String? = nil,
        playingRecordingName: String? = nil,
        isPlayingAudio: Bool = false,
        recentRecordings: [WidgetRecordingSummary] = [],
        updatedAt: Date = Date()
    ) {
        self.state = state
        self.timerOriginDate = timerOriginDate
        self.elapsedTime = elapsedTime
        self.recordSystemAudio = recordSystemAudio
        self.recordMicrophone = recordMicrophone
        self.activeMeeting = activeMeeting
        self.playingRecordingName = playingRecordingName
        self.isPlayingAudio = isPlayingAudio
        self.recentRecordings = recentRecordings
        self.updatedAt = updatedAt
    }

    public static let placeholder = WidgetSnapshot(
        state: .idle,
        timerOriginDate: nil,
        elapsedTime: 0,
        recordSystemAudio: true,
        recordMicrophone: true,
        activeMeeting: nil,
        recentRecordings: [],
        updatedAt: Date()
    )
}

public enum WidgetStateStore {
    public static let widgetBundleIdentifier = "com.rekorder.macapp.widget"
    public static let widgetKind = "com.rekorder.macapp.widget.recorder"
    private static let fileName = "widget-state.json"

    /// File URL inside the sandboxed widget's own Application Support container.
    /// The unsandboxed host app writes here directly, and the sandboxed widget reads from its own container,
    /// avoiding the need for an App Groups provisioning profile with ad-hoc signing.
    public static func widgetContainerFileURL(
        fileManager: FileManager = .default,
        isRunningInWidgetExtension: Bool = Bundle.main.bundleURL.pathExtension == "appex"
    ) -> URL {
        if isRunningInWidgetExtension,
           let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            return appSupport.appendingPathComponent(fileName)
        }
        return fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers", isDirectory: true)
            .appendingPathComponent(widgetBundleIdentifier, isDirectory: true)
            .appendingPathComponent("Data/Library/Application Support", isDirectory: true)
            .appendingPathComponent(fileName)
    }

    public static func save(_ snapshot: WidgetSnapshot, to url: URL? = nil, fileManager: FileManager = .default) {
        let targetURL = url ?? widgetContainerFileURL(fileManager: fileManager, isRunningInWidgetExtension: false)
        do {
            try fileManager.createDirectory(
                at: targetURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(snapshot)
            try data.write(to: targetURL, options: .atomic)
        } catch {
            // Non-fatal: widget will show last known state
        }
    }

    public static func load(from url: URL? = nil, fileManager: FileManager = .default) -> WidgetSnapshot {
        let sourceURL = url ?? widgetContainerFileURL(fileManager: fileManager)
        guard let data = try? Data(contentsOf: sourceURL) else {
            return .placeholder
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(WidgetSnapshot.self, from: data)) ?? .placeholder
    }
}
