import Foundation
import AVFoundation
import AppKit
import Combine

@MainActor
final class RecordingCoordinator: ObservableObject {
    @Published private(set) var state: RecordingState = .idle
    @Published private(set) var elapsedTime: TimeInterval = 0
    @Published private(set) var systemLevel: Float = 0
    @Published private(set) var micLevel: Float = 0
    @Published private(set) var recordings: [RecordingItem] = []
    @Published var errorMessage: String?
    @Published private(set) var lastSavedURL: URL?

    private(set) var lastSoundDate = Date()
    private(set) var lastSystemSoundDate = Date()
    private static let audibleLevel: Float = 0.25

    let settings: RecordingSettings
    let deviceMonitor: AudioDeviceMonitor

    private var systemTap: SystemAudioTap?
    private var micCapture: MicrophoneCapture?
    private var mixerWriter: AudioMixerWriter?

    private var timer: Timer?
    private var accumulatedTime: TimeInterval = 0
    private var segmentStartDate: Date?
    private var cancellables = Set<AnyCancellable>()

    init(settings: RecordingSettings, deviceMonitor: AudioDeviceMonitor) {
        self.settings = settings
        self.deviceMonitor = deviceMonitor

        settings.$outputDirectoryURL
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.reloadRecordings()
                }
            }
            .store(in: &cancellables)

        Task {
            await reloadRecordings()
        }
    }

    var canStartRecording: Bool {
        state == .idle && (settings.recordSystemAudio || settings.recordMicrophone)
    }

    var formattedElapsedTime: String {
        let totalSeconds = Int(elapsedTime)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        let tenths = Int((elapsedTime.truncatingRemainder(dividingBy: 1.0)) * 10)
        if hours > 0 {
            return String(format: "%d:%02d:%02d.%d", hours, minutes, seconds, tenths)
        }
        return String(format: "%02d:%02d.%d", minutes, seconds, tenths)
    }

    var activeMicrophone: AudioDeviceInfo? {
        deviceMonitor.recommendedMic(
            selectedUID: settings.selectedMicUID,
            preferNonBluetoothWhenOnBluetoothOutput: settings.preferNonBluetoothMicForAirPods
        )
    }

    /// True if the user is on AirPods/Bluetooth output AND has selected a Bluetooth mic
    /// (which will cause macOS to switch AirPods to lower-quality HFP hands-free profile).
    var isAirPodsQualityWarningActive: Bool {
        guard settings.recordMicrophone else { return false }
        guard deviceMonitor.defaultOutputDevice?.isBluetooth == true else { return false }
        return activeMicrophone?.isBluetooth == true
    }

    func toggleRecording() {
        switch state {
        case .idle:
            Task { await startRecording() }
        case .recording, .paused:
            stopRecording()
        }
    }

    func togglePause() {
        switch state {
        case .recording:
            pauseRecording()
        case .paused:
            resumeRecording()
        case .idle:
            break
        }
    }

    func startRecording() async {
        guard state == .idle else { return }
        errorMessage = nil

        guard settings.recordSystemAudio || settings.recordMicrophone else {
            errorMessage = "Enable at least System Audio or Microphone to record."
            return
        }

        if settings.recordMicrophone {
            let granted = await requestMicrophoneAccess()
            if !granted {
                errorMessage = "Microphone permission was denied. Enable it in System Settings > Privacy & Security > Microphone."
                return
            }
        }

        do {
            try settings.ensureOutputDirectoryExists()

            let now = Date()
            let targetDir = makeSessionDirectory(for: now)
            let baseName = makeBaseFileName(for: now)

            let writer = try AudioMixerWriter(
                baseDirectory: targetDir,
                baseFileName: baseName,
                format: settings.format,
                trackMode: settings.trackMode,
                sampleRate: settings.sampleRate,
                recordSystem: settings.recordSystemAudio,
                recordMic: settings.recordMicrophone
            ) { [weak self] levels in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.systemLevel = levels.systemLevel
                    self.micLevel = levels.micLevel

                    let now = Date()
                    if levels.systemLevel >= Self.audibleLevel {
                        self.lastSystemSoundDate = now
                        self.lastSoundDate = now
                    }
                    if levels.micLevel >= Self.audibleLevel {
                        self.lastSoundDate = now
                    }
                }
            }
            self.mixerWriter = writer

            if settings.recordSystemAudio {
                let tap = SystemAudioTap()
                try tap.start { buffer in
                    writer.appendSystemBuffer(buffer)
                }
                self.systemTap = tap
            }

            if settings.recordMicrophone {
                let mic = MicrophoneCapture()
                let chosenMic = activeMicrophone
                try mic.start(deviceID: chosenMic?.id) { buffer in
                    writer.appendMicBuffer(buffer)
                }
                self.micCapture = mic
            }

            accumulatedTime = 0
            elapsedTime = 0
            segmentStartDate = Date()
            lastSoundDate = Date()
            lastSystemSoundDate = Date()
            state = .recording
            startTimer()
        } catch {
            cleanupAfterFailure()
            errorMessage = error.localizedDescription
        }
    }

    func pauseRecording() {
        guard state == .recording else { return }
        if let start = segmentStartDate {
            accumulatedTime += Date().timeIntervalSince(start)
            elapsedTime = accumulatedTime
        }
        segmentStartDate = nil
        stopTimer()
        mixerWriter?.setPaused(true)
        state = .paused
        systemLevel = 0
        micLevel = 0
    }

    func resumeRecording() {
        guard state == .paused else { return }
        segmentStartDate = Date()
        lastSoundDate = Date()
        lastSystemSoundDate = Date()
        mixerWriter?.setPaused(false)
        state = .recording
        startTimer()
    }

    func stopRecording() {
        guard state != .idle else { return }

        stopTimer()
        systemTap?.stop()
        systemTap = nil

        micCapture?.stop()
        micCapture = nil

        let savedFiles = mixerWriter?.finish()
        mixerWriter = nil

        state = .idle
        elapsedTime = 0
        accumulatedTime = 0
        segmentStartDate = nil
        systemLevel = 0
        micLevel = 0

        if let primary = savedFiles?.mergedURL ?? savedFiles?.systemURL ?? savedFiles?.micURL {
            lastSavedURL = primary
        }

        Task {
            await reloadRecordings()
        }
    }

    // MARK: - Recordings Library Management

    func reloadRecordings() async {
        let rootURL = settings.outputDirectoryURL
        let items: [RecordingItem] = await Task.detached(priority: .utility) {
            Self.scanRecordings(in: rootURL)
        }.value

        self.recordings = items
    }

    func revealInFinder(_ item: RecordingItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func openOutputFolder() {
        try? settings.ensureOutputDirectoryExists()
        NSWorkspace.shared.open(settings.outputDirectoryURL)
    }

    func renameRecording(_ item: RecordingItem, to newBaseName: String) {
        let trimmed = newBaseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let ext = item.url.pathExtension
        let newURL = item.url.deletingLastPathComponent()
            .appendingPathComponent(trimmed)
            .appendingPathExtension(ext)

        guard newURL != item.url else { return }
        do {
            try FileManager.default.moveItem(at: item.url, to: newURL)
            Task { await reloadRecordings() }
        } catch {
            errorMessage = "Could not rename recording: \(error.localizedDescription)"
        }
    }

    func deleteRecording(_ item: RecordingItem) {
        do {
            try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
            Task { await reloadRecordings() }
        } catch {
            errorMessage = "Could not delete recording: \(error.localizedDescription)"
        }
    }

    // MARK: - Private Helpers

    private func cleanupAfterFailure() {
        stopTimer()
        systemTap?.stop()
        systemTap = nil
        micCapture?.stop()
        micCapture = nil
        _ = mixerWriter?.finish()
        mixerWriter = nil
        state = .idle
        systemLevel = 0
        micLevel = 0
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.state == .recording, let start = self.segmentStartDate else { return }
                self.elapsedTime = self.accumulatedTime + Date().timeIntervalSince(start)
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func makeSessionDirectory(for date: Date) -> URL {
        guard settings.organizeByDate else {
            return settings.outputDirectoryURL
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return settings.outputDirectoryURL.appendingPathComponent(formatter.string(from: date), isDirectory: true)
    }

    private func makeBaseFileName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Recording \(formatter.string(from: date))"
    }

    private func requestMicrophoneAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    private nonisolated static func scanRecordings(in directory: URL) -> [RecordingItem] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return [] }

        let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let allowedExtensions: Set<String> = ["m4a", "wav", "aac", "mp3", "caf", "aiff"]
        var results: [RecordingItem] = []

        for case let fileURL as URL in enumerator {
            guard allowedExtensions.contains(fileURL.pathExtension.lowercased()) else { continue }
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { continue }

            let createdAt = values.creationDate ?? values.contentModificationDate ?? Date()
            let fileSize = Int64(values.fileSize ?? 0)
            let duration = readAudioDuration(at: fileURL)

            results.append(RecordingItem(
                id: fileURL,
                url: fileURL,
                name: fileURL.deletingPathExtension().lastPathComponent,
                createdAt: createdAt,
                fileSize: fileSize,
                duration: duration
            ))
        }

        return results.sorted { $0.createdAt > $1.createdAt }
    }

    private nonisolated static func readAudioDuration(at url: URL) -> TimeInterval {
        if let audioFile = try? AVAudioFile(forReading: url) {
            let sampleRate = audioFile.fileFormat.sampleRate
            if sampleRate > 0 {
                return Double(audioFile.length) / sampleRate
            }
        }
        return 0
    }
}
