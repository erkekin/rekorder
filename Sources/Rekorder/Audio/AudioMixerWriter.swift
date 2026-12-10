import Foundation
import AVFoundation
import Accelerate

struct AudioLevels: Sendable {
    var systemLevel: Float = 0.0 // 0.0 ... 1.0 normalized meter value
    var micLevel: Float = 0.0    // 0.0 ... 1.0 normalized meter value
}

final class AudioMixerWriter {
    struct OutputFiles {
        let mergedURL: URL?
        let systemURL: URL?
        let micURL: URL?

        var allURLs: [URL] {
            [mergedURL, systemURL, micURL].compactMap { $0 }
        }
    }

    private let processingQueue = DispatchQueue(label: "com.rekorder.mixer-writer", qos: .userInitiated)
    private let canonicalFormat: AVAudioFormat
    private let format: RecordingFormat
    private let trackMode: TrackMode
    private let recordSystem: Bool
    private let recordMic: Bool

    private var mergedFile: AVAudioFile?
    private var systemFile: AVAudioFile?
    private var micFile: AVAudioFile?

    private(set) var outputFiles: OutputFiles

    private var systemConverter: AVAudioConverter?
    private var lastSystemFormat: AVAudioFormat?

    private var micConverter: AVAudioConverter?
    private var lastMicFormat: AVAudioFormat?

    // Stereo float ring queues for real-time mixing when both System + Mic are enabled
    private var systemLeftQueue: [Float] = []
    private var systemRightQueue: [Float] = []
    private var micLeftQueue: [Float] = []
    private var micRightQueue: [Float] = []
    private let maxBufferedFrames = 48_000 * 2 // 2 seconds max lag guard

    private var isPausedFlag = false
    private var isClosed = false

    private let onLevels: (AudioLevels) -> Void
    private let now: () -> CFAbsoluteTime
    private var latestLevels = AudioLevels()
    private var pendingSystemLevel: Float?
    private var pendingMicLevel: Float?
    private var lastLevelReportTime: CFAbsoluteTime = 0
    private var lastSystemBufferTime: CFAbsoluteTime = 0
    private var lastMicBufferTime: CFAbsoluteTime = 0

    init(
        baseDirectory: URL,
        baseFileName: String,
        format: RecordingFormat,
        trackMode: TrackMode,
        sampleRate: Double,
        recordSystem: Bool,
        recordMic: Bool,
        now: @escaping () -> CFAbsoluteTime = CFAbsoluteTimeGetCurrent,
        onLevels: @escaping (AudioLevels) -> Void
    ) throws {
        guard let canonical = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 2,
            interleaved: false
        ) else {
            throw CoreAudioError.unsupportedFormat("Could not create canonical stereo Float32 format.")
        }

        self.canonicalFormat = canonical
        self.format = format
        self.trackMode = trackMode
        self.recordSystem = recordSystem
        self.recordMic = recordMic
        self.now = now
        self.onLevels = onLevels

        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)

        let ext = format.fileExtension
        let bothSources = recordSystem && recordMic

        var mergedURL: URL?
        var systemURL: URL?
        var micURL: URL?

        if !bothSources {
            // Single source enabled -> always write a clean single file
            let singleURL = baseDirectory.appendingPathComponent("\(baseFileName).\(ext)")
            if recordSystem {
                systemURL = singleURL
                self.systemFile = try Self.makeAudioFile(at: singleURL, format: format, canonicalFormat: canonical)
            } else if recordMic {
                micURL = singleURL
                self.micFile = try Self.makeAudioFile(at: singleURL, format: format, canonicalFormat: canonical)
            }
        } else {
            switch trackMode {
            case .merged:
                mergedURL = baseDirectory.appendingPathComponent("\(baseFileName).\(ext)")
                self.mergedFile = try Self.makeAudioFile(at: mergedURL!, format: format, canonicalFormat: canonical)
            case .separate:
                systemURL = baseDirectory.appendingPathComponent("\(baseFileName) (System).\(ext)")
                micURL = baseDirectory.appendingPathComponent("\(baseFileName) (Mic).\(ext)")
                self.systemFile = try Self.makeAudioFile(at: systemURL!, format: format, canonicalFormat: canonical)
                self.micFile = try Self.makeAudioFile(at: micURL!, format: format, canonicalFormat: canonical)
            case .both:
                mergedURL = baseDirectory.appendingPathComponent("\(baseFileName).\(ext)")
                systemURL = baseDirectory.appendingPathComponent("\(baseFileName) (System).\(ext)")
                micURL = baseDirectory.appendingPathComponent("\(baseFileName) (Mic).\(ext)")
                self.mergedFile = try Self.makeAudioFile(at: mergedURL!, format: format, canonicalFormat: canonical)
                self.systemFile = try Self.makeAudioFile(at: systemURL!, format: format, canonicalFormat: canonical)
                self.micFile = try Self.makeAudioFile(at: micURL!, format: format, canonicalFormat: canonical)
            }
        }

        self.outputFiles = OutputFiles(mergedURL: mergedURL, systemURL: systemURL, micURL: micURL)
    }

    func setPaused(_ paused: Bool) {
        processingQueue.async { [weak self] in
            guard let self else { return }
            self.isPausedFlag = paused
            if paused {
                self.pendingSystemLevel = nil
                self.pendingMicLevel = nil
                self.latestLevels = AudioLevels(systemLevel: 0, micLevel: 0)
                self.onLevels(self.latestLevels)
            }
        }
    }

    func appendSystemBuffer(_ buffer: AVAudioPCMBuffer) {
        processingQueue.async { [weak self] in
            guard let self, !self.isClosed, self.recordSystem else { return }
            guard let converted = self.convert(buffer, converter: &self.systemConverter, lastFormat: &self.lastSystemFormat) else {
                return
            }

            let level = self.isPausedFlag ? 0 : Self.computeNormalizedLevel(converted)
            self.pendingSystemLevel = max(self.pendingSystemLevel ?? 0, level)
            self.lastSystemBufferTime = self.now()
            self.reportLevelsIfNeeded()

            guard !self.isPausedFlag else { return }

            if let sysFile = self.systemFile {
                try? sysFile.write(from: converted)
            }

            if self.mergedFile != nil {
                self.enqueue(converted, left: &self.systemLeftQueue, right: &self.systemRightQueue)
                self.drainMixedIfPossible(forceFlush: false)
            }
        }
    }

    func appendMicBuffer(_ buffer: AVAudioPCMBuffer) {
        processingQueue.async { [weak self] in
            guard let self, !self.isClosed, self.recordMic else { return }
            guard let converted = self.convert(buffer, converter: &self.micConverter, lastFormat: &self.lastMicFormat) else {
                return
            }

            let level = self.isPausedFlag ? 0 : Self.computeNormalizedLevel(converted)
            self.pendingMicLevel = max(self.pendingMicLevel ?? 0, level)
            self.lastMicBufferTime = self.now()
            self.reportLevelsIfNeeded()

            guard !self.isPausedFlag else { return }

            if let mFile = self.micFile {
                try? mFile.write(from: converted)
            }

            if self.mergedFile != nil {
                self.enqueue(converted, left: &self.micLeftQueue, right: &self.micRightQueue)
                self.drainMixedIfPossible(forceFlush: false)
            }
        }
    }

    func flushProcessingQueue() {
        processingQueue.sync {}
    }

    func finish() -> OutputFiles {
        processingQueue.sync {
            guard !isClosed else { return outputFiles }
            isClosed = true

            if mergedFile != nil {
                drainMixedIfPossible(forceFlush: true)
            }

            mergedFile = nil
            systemFile = nil
            micFile = nil

            systemLeftQueue.removeAll()
            systemRightQueue.removeAll()
            micLeftQueue.removeAll()
            micRightQueue.removeAll()

            onLevels(AudioLevels(systemLevel: 0, micLevel: 0))
            return outputFiles
        }
    }

    // MARK: - Private Helpers

    private static func makeAudioFile(
        at url: URL,
        format: RecordingFormat,
        canonicalFormat: AVAudioFormat
    ) throws -> AVAudioFile {
        switch format {
        case .wav:
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: canonicalFormat.sampleRate,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 24,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            return try AVAudioFile(
                forWriting: url,
                settings: settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
        case .m4a:
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: canonicalFormat.sampleRate,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            return try AVAudioFile(
                forWriting: url,
                settings: settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
        }
    }

    private func convert(
        _ inputBuffer: AVAudioPCMBuffer,
        converter: inout AVAudioConverter?,
        lastFormat: inout AVAudioFormat?
    ) -> AVAudioPCMBuffer? {
        let srcFormat = inputBuffer.format

        // Fast path: already matches canonical format
        if srcFormat.sampleRate == canonicalFormat.sampleRate &&
            srcFormat.channelCount == canonicalFormat.channelCount &&
            srcFormat.commonFormat == canonicalFormat.commonFormat &&
            srcFormat.isInterleaved == canonicalFormat.isInterleaved {
            return inputBuffer
        }

        if converter == nil || lastFormat != srcFormat {
            converter = AVAudioConverter(from: srcFormat, to: canonicalFormat)
            lastFormat = srcFormat
        }
        guard let activeConverter = converter else { return nil }

        let ratio = canonicalFormat.sampleRate / max(srcFormat.sampleRate, 1)
        let outputCapacity = AVAudioFrameCount(ceil(Double(inputBuffer.frameLength) * ratio)) + 64
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: canonicalFormat, frameCapacity: outputCapacity) else {
            return nil
        }

        var hasProvidedInput = false
        var error: NSError?
        let status = activeConverter.convert(to: outputBuffer, error: &error) { _, outStatus in
            if hasProvidedInput {
                outStatus.pointee = .noDataNow
                return nil
            }
            hasProvidedInput = true
            outStatus.pointee = .haveData
            return inputBuffer
        }

        guard status != .error, error == nil, outputBuffer.frameLength > 0 else {
            return nil
        }
        return outputBuffer
    }

    private func enqueue(_ buffer: AVAudioPCMBuffer, left: inout [Float], right: inout [Float]) {
        guard let channelData = buffer.floatChannelData else { return }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return }

        let leftPtr = channelData[0]
        let rightPtr = buffer.format.channelCount > 1 ? channelData[1] : channelData[0]

        left.append(contentsOf: UnsafeBufferPointer(start: leftPtr, count: frameCount))
        right.append(contentsOf: UnsafeBufferPointer(start: rightPtr, count: frameCount))

        // Prevent unbounded memory growth if one audio source temporarily stalls
        if left.count > maxBufferedFrames {
            let overflow = left.count - maxBufferedFrames
            left.removeFirst(overflow)
            right.removeFirst(overflow)
        }
    }

    static func framesToWrite(
        sysCount: Int,
        micCount: Int,
        lagThreshold: Int,
        forceFlush: Bool
    ) -> Int {
        if forceFlush {
            return max(sysCount, micCount)
        }
        let minCount = min(sysCount, micCount)
        let excessFrames = max(0, max(sysCount, micCount) - lagThreshold)
        return max(minCount, excessFrames)
    }

    private func drainMixedIfPossible(forceFlush: Bool) {
        guard let mergedFile else { return }

        let sysCount = systemLeftQueue.count
        let micCount = micLeftQueue.count

        // Mix overlapping frames immediately, and also drain any excess above the
        // 0.25s lag threshold even when the lagging stream has a small non-empty buffer.
        let lagThreshold = Int(canonicalFormat.sampleRate * 0.25)
        let framesToWrite = Self.framesToWrite(
            sysCount: sysCount,
            micCount: micCount,
            lagThreshold: lagThreshold,
            forceFlush: forceFlush
        )

        guard framesToWrite > 0 else { return }

        guard let mixBuffer = AVAudioPCMBuffer(
            pcmFormat: canonicalFormat,
            frameCapacity: AVAudioFrameCount(framesToWrite)
        ), let dstData = mixBuffer.floatChannelData else {
            return
        }
        mixBuffer.frameLength = AVAudioFrameCount(framesToWrite)

        let dstL = dstData[0]
        let dstR = dstData[1]

        let sysAvailable = min(framesToWrite, sysCount)
        let micAvailable = min(framesToWrite, micCount)

        Self.mixSamples(
            systemLeft: systemLeftQueue,
            systemRight: systemRightQueue,
            sysAvailable: sysAvailable,
            micLeft: micLeftQueue,
            micRight: micRightQueue,
            micAvailable: micAvailable,
            framesToWrite: framesToWrite,
            dstLeft: dstL,
            dstRight: dstR
        )

        if sysAvailable > 0 {
            systemLeftQueue.removeFirst(sysAvailable)
            systemRightQueue.removeFirst(sysAvailable)
        }
        if micAvailable > 0 {
            micLeftQueue.removeFirst(micAvailable)
            micRightQueue.removeFirst(micAvailable)
        }

        try? mergedFile.write(from: mixBuffer)
    }

    static func mixSamples(
        systemLeft: [Float],
        systemRight: [Float],
        sysAvailable: Int,
        micLeft: [Float],
        micRight: [Float],
        micAvailable: Int,
        framesToWrite: Int,
        dstLeft: UnsafeMutablePointer<Float>,
        dstRight: UnsafeMutablePointer<Float>
    ) {
        let overlap = min(sysAvailable, micAvailable)

        // 1. Overlapping region: both system and mic samples are present (no per-sample bounds checks)
        for i in 0..<overlap {
            dstLeft[i] = tanhf(systemLeft[i] + micLeft[i])
            dstRight[i] = tanhf(systemRight[i] + micRight[i])
        }

        // 2. Remaining system-only region (when sysAvailable > micAvailable)
        if sysAvailable > overlap {
            for i in overlap..<sysAvailable {
                dstLeft[i] = tanhf(systemLeft[i])
                dstRight[i] = tanhf(systemRight[i])
            }
        }

        // 3. Remaining mic-only region (when micAvailable > sysAvailable)
        if micAvailable > overlap {
            for i in overlap..<micAvailable {
                dstLeft[i] = tanhf(micLeft[i])
                dstRight[i] = tanhf(micRight[i])
            }
        }

        let covered = max(sysAvailable, micAvailable)
        if framesToWrite > covered {
            for i in covered..<framesToWrite {
                dstLeft[i] = 0
                dstRight[i] = 0
            }
        }
    }

    private static func computeNormalizedLevel(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData else { return 0 }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return 0 }

        var rmsL: Float = 0
        vDSP_rmsqv(channelData[0], 1, &rmsL, vDSP_Length(frameCount))

        var rmsR: Float = rmsL
        if buffer.format.channelCount > 1 {
            vDSP_rmsqv(channelData[1], 1, &rmsR, vDSP_Length(frameCount))
        }

        let rms = max(rmsL, rmsR)
        guard rms > 0.00001 else { return 0 }

        // Map -60 dB ... 0 dB to 0.0 ... 1.0
        let db = 20 * log10f(rms)
        let normalized = (db + 60.0) / 60.0
        return max(0.0, min(1.0, normalized))
    }

    private func reportLevelsIfNeeded() {
        let now = self.now()
        if now - lastLevelReportTime >= 0.04 { // ~25 fps smooth meter updates
            lastLevelReportTime = now
            if let sysPeak = pendingSystemLevel {
                latestLevels.systemLevel = sysPeak
                pendingSystemLevel = nil
            } else if now - lastSystemBufferTime > 0.5 {
                latestLevels.systemLevel = 0
            }
            if let micPeak = pendingMicLevel {
                latestLevels.micLevel = micPeak
                pendingMicLevel = nil
            } else if now - lastMicBufferTime > 0.5 {
                latestLevels.micLevel = 0
            }
            onLevels(latestLevels)
        }
    }
}
