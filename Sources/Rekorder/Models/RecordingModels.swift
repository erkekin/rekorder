import Foundation
import CoreAudio

enum RecordingFormat: String, CaseIterable, Identifiable, Codable {
    case m4a = "m4a"
    case wav = "wav"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .m4a: return "M4A (AAC)"
        case .wav: return "WAV (Lossless PCM)"
        }
    }

    var fileExtension: String { rawValue }
}

enum TrackMode: String, CaseIterable, Identifiable, Codable {
    case merged = "merged"
    case separate = "separate"
    case both = "both"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .merged: return "Merged (Single File)"
        case .separate: return "Separate Files"
        case .both: return "Merged + Separate"
        }
    }

    var description: String {
        switch self {
        case .merged: return "Combines system audio and microphone into one stereo file."
        case .separate: return "Saves system audio and microphone to individual files."
        case .both: return "Saves a merged file plus individual system and mic tracks."
        }
    }
}

enum RecordingState: Equatable {
    case idle
    case recording
    case paused
}

struct AudioDeviceInfo: Identifiable, Hashable {
    let id: AudioObjectID
    let uid: String
    let name: String
    let transportType: UInt32
    let hasInput: Bool
    let hasOutput: Bool
    let sampleRate: Double

    var isBluetooth: Bool {
        transportType == kAudioDeviceTransportTypeBluetooth ||
        transportType == kAudioDeviceTransportTypeBluetoothLE
    }

    var isBuiltIn: Bool {
        transportType == kAudioDeviceTransportTypeBuiltIn
    }

    var isAirPods: Bool {
        isBluetooth && name.localizedCaseInsensitiveContains("AirPods")
    }
}

struct MeetingApp: Identifiable, Hashable, Codable {
    var bundleIDPrefix: String
    var name: String

    var id: String { bundleIDPrefix }

    static let defaults: [MeetingApp] = [
        MeetingApp(bundleIDPrefix: "us.zoom.xos", name: "Zoom"),
        MeetingApp(bundleIDPrefix: "com.microsoft.teams", name: "Microsoft Teams"),
        MeetingApp(bundleIDPrefix: "com.tinyspeck.slackmacgap", name: "Slack"),
        MeetingApp(bundleIDPrefix: "Cisco-Systems.Spark", name: "Webex"),
        MeetingApp(bundleIDPrefix: "com.webex.meetingmanager", name: "Webex"),
        MeetingApp(bundleIDPrefix: "com.apple.FaceTime", name: "FaceTime"),
        MeetingApp(bundleIDPrefix: "com.apple.avconferenced", name: "FaceTime"),
        MeetingApp(bundleIDPrefix: "com.hnc.Discord", name: "Discord"),
        MeetingApp(bundleIDPrefix: "net.whatsapp.WhatsApp", name: "WhatsApp"),
        MeetingApp(bundleIDPrefix: "com.google.Chrome", name: "Google Chrome"),
        MeetingApp(bundleIDPrefix: "com.apple.WebKit.GPU", name: "Safari"),
        MeetingApp(bundleIDPrefix: "com.microsoft.edgemac", name: "Microsoft Edge"),
        MeetingApp(bundleIDPrefix: "org.mozilla.firefox", name: "Firefox"),
        MeetingApp(bundleIDPrefix: "company.thebrowser.Browser", name: "Arc"),
        MeetingApp(bundleIDPrefix: "com.brave.Browser", name: "Brave")
    ]
}

struct RecordingItem: Identifiable, Hashable {
    let id: URL
    let url: URL
    let name: String
    let createdAt: Date
    let fileSize: Int64
    let duration: TimeInterval

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var formattedDuration: String {
        let totalSeconds = Int(duration.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var dateSectionTitle: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(createdAt) { return "Today" }
        if calendar.isDateInYesterday(createdAt) { return "Yesterday" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: createdAt)
    }

    var formattedTime: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: createdAt)
    }
}

final class RecordingSettings: ObservableObject {
    @Published var outputDirectoryURL: URL {
        didSet {
            UserDefaults.standard.set(outputDirectoryURL.path, forKey: Keys.outputDirectory)
        }
    }

    @Published var format: RecordingFormat {
        didSet {
            UserDefaults.standard.set(format.rawValue, forKey: Keys.format)
        }
    }

    @Published var trackMode: TrackMode {
        didSet {
            UserDefaults.standard.set(trackMode.rawValue, forKey: Keys.trackMode)
        }
    }

    @Published var sampleRate: Double {
        didSet {
            UserDefaults.standard.set(sampleRate, forKey: Keys.sampleRate)
        }
    }

    @Published var organizeByDate: Bool {
        didSet {
            UserDefaults.standard.set(organizeByDate, forKey: Keys.organizeByDate)
        }
    }

    @Published var preferNonBluetoothMicForAirPods: Bool {
        didSet {
            UserDefaults.standard.set(preferNonBluetoothMicForAirPods, forKey: Keys.preferNonBluetoothMic)
        }
    }

    @Published var recordSystemAudio: Bool {
        didSet {
            UserDefaults.standard.set(recordSystemAudio, forKey: Keys.recordSystemAudio)
        }
    }

    @Published var recordMicrophone: Bool {
        didSet {
            UserDefaults.standard.set(recordMicrophone, forKey: Keys.recordMicrophone)
        }
    }

    @Published var selectedMicUID: String {
        didSet {
            UserDefaults.standard.set(selectedMicUID, forKey: Keys.selectedMicUID)
        }
    }

    @Published var autoDetectMeetings: Bool {
        didSet {
            UserDefaults.standard.set(autoDetectMeetings, forKey: Keys.autoDetectMeetings)
        }
    }

    @Published var autoStartMeetingRecording: Bool {
        didSet {
            UserDefaults.standard.set(autoStartMeetingRecording, forKey: Keys.autoStartMeetingRecording)
        }
    }

    @Published var autoStopSilenceSeconds: Double {
        didSet {
            UserDefaults.standard.set(autoStopSilenceSeconds, forKey: Keys.autoStopSilenceSeconds)
        }
    }

    @Published var meetingApps: [MeetingApp] {
        didSet {
            if meetingApps == MeetingApp.defaults {
                UserDefaults.standard.removeObject(forKey: Keys.meetingApps)
            } else if let data = try? JSONEncoder().encode(meetingApps) {
                UserDefaults.standard.set(data, forKey: Keys.meetingApps)
            }
        }
    }

    private enum Keys {
        static let outputDirectory = "rekorder.outputDirectory"
        static let format = "rekorder.format"
        static let trackMode = "rekorder.trackMode"
        static let sampleRate = "rekorder.sampleRate"
        static let organizeByDate = "rekorder.organizeByDate"
        static let preferNonBluetoothMic = "rekorder.preferNonBluetoothMic"
        static let recordSystemAudio = "rekorder.recordSystemAudio"
        static let recordMicrophone = "rekorder.recordMicrophone"
        static let selectedMicUID = "rekorder.selectedMicUID"
        static let autoDetectMeetings = "rekorder.autoDetectMeetings"
        static let autoStartMeetingRecording = "rekorder.autoStartMeetingRecording"
        static let autoStopSilenceSeconds = "rekorder.autoStopSilenceSeconds"
        static let meetingApps = "rekorder.meetingApps"
    }

    static var defaultOutputDirectory: URL {
        let musicDir = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
        return musicDir.appendingPathComponent("Rekorder", isDirectory: true)
    }

    init() {
        let defaults = UserDefaults.standard

        if let savedPath = defaults.string(forKey: Keys.outputDirectory), !savedPath.isEmpty {
            self.outputDirectoryURL = URL(fileURLWithPath: savedPath, isDirectory: true)
        } else {
            self.outputDirectoryURL = Self.defaultOutputDirectory
        }

        if let rawFormat = defaults.string(forKey: Keys.format),
           let parsed = RecordingFormat(rawValue: rawFormat) {
            self.format = parsed
        } else {
            self.format = .m4a
        }

        if let rawMode = defaults.string(forKey: Keys.trackMode),
           let parsed = TrackMode(rawValue: rawMode) {
            self.trackMode = parsed
        } else {
            self.trackMode = .merged
        }

        let savedRate = defaults.double(forKey: Keys.sampleRate)
        self.sampleRate = savedRate > 0 ? savedRate : 48_000

        if defaults.object(forKey: Keys.organizeByDate) != nil {
            self.organizeByDate = defaults.bool(forKey: Keys.organizeByDate)
        } else {
            self.organizeByDate = true
        }

        if defaults.object(forKey: Keys.preferNonBluetoothMic) != nil {
            self.preferNonBluetoothMicForAirPods = defaults.bool(forKey: Keys.preferNonBluetoothMic)
        } else {
            self.preferNonBluetoothMicForAirPods = true
        }

        if defaults.object(forKey: Keys.recordSystemAudio) != nil {
            self.recordSystemAudio = defaults.bool(forKey: Keys.recordSystemAudio)
        } else {
            self.recordSystemAudio = true
        }

        if defaults.object(forKey: Keys.recordMicrophone) != nil {
            self.recordMicrophone = defaults.bool(forKey: Keys.recordMicrophone)
        } else {
            self.recordMicrophone = false
        }

        self.selectedMicUID = defaults.string(forKey: Keys.selectedMicUID) ?? ""

        if defaults.object(forKey: Keys.autoDetectMeetings) != nil {
            self.autoDetectMeetings = defaults.bool(forKey: Keys.autoDetectMeetings)
        } else {
            self.autoDetectMeetings = true
        }

        self.autoStartMeetingRecording = defaults.bool(forKey: Keys.autoStartMeetingRecording)

        if defaults.object(forKey: Keys.autoStopSilenceSeconds) != nil {
            self.autoStopSilenceSeconds = defaults.double(forKey: Keys.autoStopSilenceSeconds)
        } else {
            self.autoStopSilenceSeconds = 120
        }

        if let data = defaults.data(forKey: Keys.meetingApps),
           let saved = try? JSONDecoder().decode([MeetingApp].self, from: data) {
            self.meetingApps = saved
        } else {
            self.meetingApps = MeetingApp.defaults
        }
    }

    func meetingAppName(forBundleID bundleID: String) -> String? {
        meetingApps.first { !$0.bundleIDPrefix.isEmpty && bundleID.hasPrefix($0.bundleIDPrefix) }?.name
    }

    func ensureOutputDirectoryExists() throws {
        try FileManager.default.createDirectory(at: outputDirectoryURL, withIntermediateDirectories: true)
    }
}
