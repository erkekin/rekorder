import XCTest
import AVFoundation
import CoreAudio
@testable import Rekorder

final class SystemAudioTapTests: XCTestCase {
    func testMakePCMBufferComputesFrameCountAndCopiesSamples() throws {
        let format = try XCTUnwrap(AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 2,
            interleaved: true
        ))
        var samples: [Float] = [0.25, -0.25, 0.5, -0.5, 0.75, -0.75, 1.0, -1.0]
        let byteSize = UInt32(samples.count * MemoryLayout<Float>.size)

        let pcmBuffer: AVAudioPCMBuffer? = samples.withUnsafeMutableBytes { rawBuffer in
            var audioBufferList = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(
                    mNumberChannels: 2,
                    mDataByteSize: byteSize,
                    mData: rawBuffer.baseAddress
                )
            )
            return withUnsafePointer(to: &audioBufferList) { ptr in
                SystemAudioTap.makePCMBuffer(from: ptr, format: format)
            }
        }

        let buffer = try XCTUnwrap(pcmBuffer)
        XCTAssertEqual(buffer.frameLength, 4)

        let dstList = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let copiedFloats = try XCTUnwrap(dstList.first?.mData?.assumingMemoryBound(to: Float.self))
        let copiedArray = Array(UnsafeBufferPointer(start: copiedFloats, count: samples.count))
        XCTAssertEqual(copiedArray, samples)
    }
}
