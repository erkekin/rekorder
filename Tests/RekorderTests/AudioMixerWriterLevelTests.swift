import XCTest
import AVFoundation
@testable import Rekorder

final class AudioMixerWriterLevelTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("rekorder-level-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeBuffer(amplitude: Float, frames: AVAudioFrameCount = 256) throws -> AVAudioPCMBuffer {
        let format = try XCTUnwrap(AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 2,
            interleaved: false
        ))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let channelData = try XCTUnwrap(buffer.floatChannelData)
        for ch in 0..<2 {
            for i in 0..<Int(frames) {
                channelData[ch][i] = amplitude
            }
        }
        return buffer
    }

    func testThrottleWindowPreservesAudiblePeakWhenFollowedBySilence() throws {
        var reported: [AudioLevels] = []
        let lock = NSLock()
        var currentTime: CFAbsoluteTime = 100.0

        let writer = try AudioMixerWriter(
            baseDirectory: tempDir,
            baseFileName: "LevelTest",
            format: .wav,
            trackMode: .merged,
            sampleRate: 48_000,
            recordSystem: true,
            recordMic: false,
            now: { currentTime },
            onLevels: { levels in
                lock.lock()
                reported.append(levels)
                lock.unlock()
            }
        )

        let silent = try makeBuffer(amplitude: 0.0)
        let loud = try makeBuffer(amplitude: 0.5)

        // 1. Trigger initial level report at t = 100.000
        writer.appendSystemBuffer(silent)
        writer.flushProcessingQueue()
        XCTAssertEqual(reported.count, 1)
        XCTAssertEqual(reported[0].systemLevel, 0.0, accuracy: 0.001)

        // 2. Inside the 40 ms throttle window, append a loud buffer followed by silence
        currentTime = 100.010
        writer.appendSystemBuffer(loud)
        writer.flushProcessingQueue()
        XCTAssertEqual(reported.count, 1, "Loud buffer inside the 40 ms window should be held, not reported immediately")

        currentTime = 100.020
        writer.appendSystemBuffer(silent)
        writer.flushProcessingQueue()
        XCTAssertEqual(reported.count, 1, "Trailing silence inside the same window should not emit early")

        // 3. Advance past the 40 ms throttle and trigger the window's report with a silent buffer
        currentTime = 100.045
        writer.appendSystemBuffer(silent)
        writer.flushProcessingQueue()
        XCTAssertEqual(reported.count, 2)
        XCTAssertGreaterThan(reported[1].systemLevel, 0.25, "That window's report should preserve the loud peak")

        // 4. Next window with only silence should drop back to 0 (pending peak cleared)
        currentTime = 100.090
        writer.appendSystemBuffer(silent)
        writer.flushProcessingQueue()
        XCTAssertEqual(reported.count, 3)
        XCTAssertEqual(reported[2].systemLevel, 0.0, accuracy: 0.001)

        _ = writer.finish()
    }

    func testPauseClearsPendingPeakAndResetsMeters() throws {
        var reported: [AudioLevels] = []
        let lock = NSLock()
        var currentTime: CFAbsoluteTime = 200.0

        let writer = try AudioMixerWriter(
            baseDirectory: tempDir,
            baseFileName: "PauseLevelTest",
            format: .wav,
            trackMode: .merged,
            sampleRate: 48_000,
            recordSystem: true,
            recordMic: false,
            now: { currentTime },
            onLevels: { levels in
                lock.lock()
                reported.append(levels)
                lock.unlock()
            }
        )

        let silent = try makeBuffer(amplitude: 0.0)
        let loud = try makeBuffer(amplitude: 0.5)

        // Initial report
        writer.appendSystemBuffer(silent)
        writer.flushProcessingQueue()
        XCTAssertEqual(reported.count, 1)

        // Buffer a loud peak inside the throttle window, then pause before the window elapses
        currentTime = 200.010
        writer.appendSystemBuffer(loud)
        writer.flushProcessingQueue()
        XCTAssertEqual(reported.count, 1)

        writer.setPaused(true)
        writer.flushProcessingQueue()
        XCTAssertEqual(reported.count, 2)
        XCTAssertEqual(reported[1].systemLevel, 0.0, accuracy: 0.001)

        // Resuming and reporting after the throttle window should not leak the pre-pause peak
        writer.setPaused(false)
        currentTime = 200.060
        writer.appendSystemBuffer(silent)
        writer.flushProcessingQueue()
        XCTAssertEqual(reported.count, 3)
        XCTAssertEqual(reported[2].systemLevel, 0.0, accuracy: 0.001)

        _ = writer.finish()
    }
}
