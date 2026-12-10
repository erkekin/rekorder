import Foundation
import CoreAudio
import AVFoundation

final class MicrophoneCapture {
    typealias BufferHandler = (AVAudioPCMBuffer) -> Void

    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var format: AVAudioFormat?
    private var formatListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private let ioQueue = DispatchQueue(label: "com.rekorder.mic-io", qos: .userInteractive)

    deinit {
        stop()
    }

    func start(deviceID requestedID: AudioObjectID?, onBuffer: @escaping BufferHandler) throws {
        stop()

        var device = requestedID ?? AudioObjectID(kAudioObjectUnknown)
        if device == kAudioObjectUnknown {
            device = CoreAudioHelpers.getDefaultInputDeviceID() ?? AudioObjectID(kAudioObjectUnknown)
        }
        guard device != kAudioObjectUnknown else {
            throw CoreAudioError.missingProperty("No microphone input device is available.")
        }

        format = try Self.inputFormat(of: device)
        deviceID = device

        do {
            var createdIOProcID: AudioDeviceIOProcID?
            let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&createdIOProcID, device, ioQueue) {
                [weak self] _, inInputData, _, outOutputData, _ in
                for output in UnsafeMutableAudioBufferListPointer(outOutputData) {
                    if let data = output.mData {
                        memset(data, 0, Int(output.mDataByteSize))
                    }
                }
                guard let format = self?.format,
                      let buffer = SystemAudioTap.makePCMBuffer(from: inInputData, format: format) else {
                    return
                }
                onBuffer(buffer)
            }
            guard ioStatus == noErr, let validIOProcID = createdIOProcID else {
                throw CoreAudioError.status(ioStatus, "Failed to create Core Audio IOProc for microphone")
            }
            ioProcID = validIOProcID

            installFormatListeners(on: device)

            let startStatus = AudioDeviceStart(device, validIOProcID)
            guard startStatus == noErr else {
                throw CoreAudioError.status(startStatus, "Failed to start microphone input device")
            }
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        guard deviceID != kAudioObjectUnknown else { return }

        if let procID = ioProcID {
            AudioDeviceStop(deviceID, procID)
            AudioDeviceDestroyIOProcID(deviceID, procID)
            ioProcID = nil
        }

        for (address, block) in formatListeners {
            var mutableAddress = address
            AudioObjectRemovePropertyListenerBlock(deviceID, &mutableAddress, ioQueue, block)
        }
        formatListeners.removeAll()

        deviceID = kAudioObjectUnknown
    }

    // Keeps the buffer format current when the hardware changes it mid-recording
    // (e.g. AirPods switching between 16kHz/24kHz HFP and 48kHz).
    private func installFormatListeners(on device: AudioObjectID) {
        let addresses = [
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyNominalSampleRate,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamConfiguration,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
        ]

        for var address in addresses {
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                if let updated = try? Self.inputFormat(of: device) {
                    self?.format = updated
                }
            }
            if AudioObjectAddPropertyListenerBlock(device, &address, ioQueue, block) == noErr {
                formatListeners.append((address, block))
            }
        }
    }

    private static func inputFormat(of device: AudioObjectID) throws -> AVAudioFormat {
        var description = try CoreAudioHelpers.getInputStreamDescription(deviceID: device)
        guard description.mSampleRate > 0, description.mChannelsPerFrame > 0,
              let format = AVAudioFormat(streamDescription: &description) else {
            throw CoreAudioError.unsupportedFormat("The selected microphone reports no usable input format.")
        }
        return format
    }
}
