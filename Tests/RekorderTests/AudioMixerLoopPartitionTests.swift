import XCTest
@testable import Rekorder

final class AudioMixerLoopPartitionTests: XCTestCase {
    private func referenceMix(
        systemLeft: [Float],
        systemRight: [Float],
        sysAvailable: Int,
        micLeft: [Float],
        micRight: [Float],
        micAvailable: Int,
        framesToWrite: Int
    ) -> ([Float], [Float]) {
        var outL = [Float](repeating: 0, count: framesToWrite)
        var outR = [Float](repeating: 0, count: framesToWrite)
        for i in 0..<framesToWrite {
            let sL = i < sysAvailable ? systemLeft[i] : 0
            let sR = i < sysAvailable ? systemRight[i] : 0
            let mL = i < micAvailable ? micLeft[i] : 0
            let mR = i < micAvailable ? micRight[i] : 0
            outL[i] = tanhf(sL + mL)
            outR[i] = tanhf(sR + mR)
        }
        return (outL, outR)
    }

    private func assertPartitionMatchesReference(sysCount: Int, micCount: Int) {
        let sysL = (0..<sysCount).map { Float($0 + 1) * 0.1 }
        let sysR = (0..<sysCount).map { Float($0 + 1) * -0.05 }
        let micL = (0..<micCount).map { Float($0 + 1) * 0.2 }
        let micR = (0..<micCount).map { Float($0 + 1) * 0.15 }

        let framesToWrite = max(sysCount, micCount)
        guard framesToWrite > 0 else { return }

        var actualL = [Float](repeating: -1, count: framesToWrite)
        var actualR = [Float](repeating: -1, count: framesToWrite)

        actualL.withUnsafeMutableBufferPointer { ptrL in
            actualR.withUnsafeMutableBufferPointer { ptrR in
                AudioMixerWriter.mixSamples(
                    systemLeft: sysL,
                    systemRight: sysR,
                    sysAvailable: sysCount,
                    micLeft: micL,
                    micRight: micR,
                    micAvailable: micCount,
                    framesToWrite: framesToWrite,
                    dstLeft: ptrL.baseAddress!,
                    dstRight: ptrR.baseAddress!
                )
            }
        }

        let (expectedL, expectedR) = referenceMix(
            systemLeft: sysL,
            systemRight: sysR,
            sysAvailable: sysCount,
            micLeft: micL,
            micRight: micR,
            micAvailable: micCount,
            framesToWrite: framesToWrite
        )

        XCTAssertEqual(actualL, expectedL)
        XCTAssertEqual(actualR, expectedR)
    }

    func testPartitionedMixMatchesReferenceAcrossAllRegimes() {
        assertPartitionMatchesReference(sysCount: 16, micCount: 16)
        assertPartitionMatchesReference(sysCount: 24, micCount: 8)
        assertPartitionMatchesReference(sysCount: 7, micCount: 19)
        assertPartitionMatchesReference(sysCount: 12, micCount: 0)
        assertPartitionMatchesReference(sysCount: 0, micCount: 12)
    }
}
