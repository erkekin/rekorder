import XCTest
import AVFoundation
@testable import Rekorder

final class AudioMixerWriterTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("rekorder-mixer-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testFramesToWriteCapsQueueAtLagThresholdEvenWhenBothQueuesAreNonEmpty() {
        // Lean counterexample: sysCount = 12_512, micCount = 1, lagThreshold = 12_000.
        // Previously wrote only minCount (1), leaving 12_511 > 12_000 frames queued.
        let written = AudioMixerWriter.framesToWrite(
            sysCount: 12_512,
            micCount: 1,
            lagThreshold: 12_000,
            forceFlush: false
        )
        XCTAssertEqual(written, 512)
        XCTAssertLessThanOrEqual(12_512 - min(written, 12_512), 12_000)
        XCTAssertEqual(1 - min(written, 1), 0)
    }

    func testFramesToWriteMixesOverlapWithinLagThreshold() {
        XCTAssertEqual(
            AudioMixerWriter.framesToWrite(
                sysCount: 512,
                micCount: 480,
                lagThreshold: 12_000,
                forceFlush: false
            ),
            480
        )
        XCTAssertEqual(
            AudioMixerWriter.framesToWrite(
                sysCount: 512,
                micCount: 0,
                lagThreshold: 12_000,
                forceFlush: false
            ),
            0
        )
        XCTAssertEqual(
            AudioMixerWriter.framesToWrite(
                sysCount: 512,
                micCount: 0,
                lagThreshold: 12_000,
                forceFlush: true
            ),
            512
        )
    }
}
