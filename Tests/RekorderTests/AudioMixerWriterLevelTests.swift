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

        let writer = try AudioMixerWriter(
            baseDirectory: tempDir,
            baseFileName: "LevelTest",
            format: .wav,
            trackMode: .merged,
            sampleRate: 48_000,
            recordSystem: true,
            recordMic: false,
            onLevels: { levels in
                lock.lock()
                reported.append(levels)
                lock.unlock()
            }
        )

        let silent = try makeBuffer(amplitude: 0.0)
        let loud = try makeBuffer(amplitude: 0.5)

        // 1. Trigger initial level report at t = 0
        writer.appendSystemBuffer(silent)
        Thread.sleep(forTimeInterval: 0.01)

        // 2. Within the next 40ms window, append a loud buffer followed immediately by a silent buffer
        writer.appendSystemBuffer(loud)
        writer.appendSystemBuffer(silent)

        // 3. Wait past the 40ms throttle and trigger the report with another silent buffer
        Thread.sleep(forTimeInterval: 0.045)
        writer.appendSystemBuffer(silent)
        _ = writer.finish()

        lock.lock()
        let maxReportedSystemLevel = reported.map(\.systemLevel).max() ?? 0
        lock.unlock()

        XCTAssertGreaterThan(maxReportedSystemLevel, 0.25)
    }
}
