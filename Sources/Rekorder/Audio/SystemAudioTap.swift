import Foundation
import CoreAudio
import AudioToolbox
import AVFoundation

final class SystemAudioTap {
    typealias BufferHandler = (AVAudioPCMBuffer) -> Void

    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private var tapFormat: AVAudioFormat?
    private let ioQueue = DispatchQueue(label: "com.rekorder.system-tap-io", qos: .userInteractive)
    private var isRunning = false

    deinit {
        stop()
    }

    func start(onBuffer: @escaping BufferHandler) throws {
        guard !isRunning else { return }

        // Exclude our own process so playback inside Rekorder never loops back into the tap.
        var excludedProcesses: [AudioObjectID] = []
        if let selfProcessID = CoreAudioHelpers.getProcessObjectID(for: ProcessInfo.processInfo.processIdentifier) {
            excludedProcesses.append(selfProcessID)
        }

        let tapDescription = CATapDescription(stereoGlobalTapButExcludeProcesses: excludedProcesses)
        tapDescription.name = "Rekorder System Audio Tap"
        tapDescription.uuid = UUID()
        tapDescription.isPrivate = true
        tapDescription.muteBehavior = .unmuted

        var createdTapID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(tapDescription, &createdTapID)
        guard tapStatus == noErr, createdTapID != kAudioObjectUnknown else {
            throw CoreAudioError.status(
                tapStatus,
                "Could not create system audio tap. Please allow System Audio Recording in System Settings > Privacy & Security."
            )
        }
        self.tapID = createdTapID

        do {
            var streamDesc = try CoreAudioHelpers.getTapStreamDescription(tapID: createdTapID)
            guard let format = AVAudioFormat(streamDescription: &streamDesc) else {
                throw CoreAudioError.unsupportedFormat("Could not build AVAudioFormat from tap stream description.")
            }
            self.tapFormat = format

            // Tap-only private aggregate device: does NOT bind a physical output sub-device,
            // so switching between AirPods, Bluetooth headphones, speakers, or HDMI works seamlessly.
            let aggregateUID = "com.rekorder.tap-aggregate.\(UUID().uuidString)"
            let aggregateDict: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Rekorder Tap Device",
                kAudioAggregateDeviceUIDKey: aggregateUID,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [
                    [
                        kAudioSubTapDriftCompensationKey: true,
                        kAudioSubTapUIDKey: tapDescription.uuid.uuidString
                    ]
                ]
            ]

            var createdAggID = AudioObjectID(kAudioObjectUnknown)
            let aggStatus = AudioHardwareCreateAggregateDevice(aggregateDict as CFDictionary, &createdAggID)
            guard aggStatus == noErr, createdAggID != kAudioObjectUnknown else {
                throw CoreAudioError.status(aggStatus, "Failed to create aggregate audio device for system tap")
            }
            self.aggregateDeviceID = createdAggID

            var createdIOProcID: AudioDeviceIOProcID?
            let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&createdIOProcID, createdAggID, ioQueue) {
                _, inInputData, _, _, _ in
                guard let buffer = Self.makePCMBuffer(from: inInputData, format: format) else {
                    return
                }
                onBuffer(buffer)
            }

            guard ioStatus == noErr, let validIOProcID = createdIOProcID else {
                throw CoreAudioError.status(ioStatus, "Failed to create Core Audio IOProc for system tap")
            }
            self.ioProcID = validIOProcID

            let startStatus = AudioDeviceStart(createdAggID, validIOProcID)
            guard startStatus == noErr else {
                throw CoreAudioError.status(startStatus, "Failed to start system audio tap device")
            }

            self.isRunning = true
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        isRunning = false

        if aggregateDeviceID != kAudioObjectUnknown {
            if let procID = ioProcID {
                AudioDeviceStop(aggregateDeviceID, procID)
                AudioDeviceDestroyIOProcID(aggregateDeviceID, procID)
                ioProcID = nil
            }
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            aggregateDeviceID = kAudioObjectUnknown
        }

        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }

        tapFormat = nil
    }

    private static func makePCMBuffer(
        from audioBufferListPtr: UnsafePointer<AudioBufferList>,
        format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let bufferList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audioBufferListPtr))
        guard let firstBuf = bufferList.first, firstBuf.mDataByteSize > 0 else {
            return nil
        }

        let bytesPerFrame = Int(format.streamDescription.pointee.mBytesPerFrame)
        guard bytesPerFrame > 0 else { return nil }

        let frameCount = AVAudioFrameCount(Int(firstBuf.mDataByteSize) / bytesPerFrame)
        guard frameCount > 0, let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        pcmBuffer.frameLength = frameCount

        let dstList = UnsafeMutableAudioBufferListPointer(pcmBuffer.mutableAudioBufferList)
        let copyCount = min(bufferList.count, dstList.count)
        for i in 0..<copyCount {
            guard let srcData = bufferList[i].mData, let dstData = dstList[i].mData else { continue }
            let byteCount = min(Int(bufferList[i].mDataByteSize), Int(dstList[i].mDataByteSize))
            memcpy(dstData, srcData, byteCount)
            dstList[i].mDataByteSize = UInt32(byteCount)
        }

        return pcmBuffer
    }
}
