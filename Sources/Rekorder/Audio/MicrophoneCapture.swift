import Foundation
import CoreAudio
import AudioToolbox
import AVFoundation

final class MicrophoneCapture {
    typealias BufferHandler = (AVAudioPCMBuffer) -> Void

    private var engine: AVAudioEngine?
    private var isRunning = false
    private var configObserver: NSObjectProtocol?
    private var currentDeviceID: AudioObjectID?
    private var currentHandler: BufferHandler?

    deinit {
        stop()
    }

    func start(deviceID: AudioObjectID?, onBuffer: @escaping BufferHandler) throws {
        stop()

        self.currentDeviceID = deviceID
        self.currentHandler = onBuffer

        try startEngine(deviceID: deviceID, onBuffer: onBuffer)
    }

    private func startEngine(deviceID: AudioObjectID?, onBuffer: @escaping BufferHandler) throws {
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode

        if let deviceID = deviceID, deviceID != kAudioObjectUnknown, let audioUnit = inputNode.audioUnit {
            var mutableDeviceID = deviceID
            let status = AudioUnitSetProperty(
                audioUnit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &mutableDeviceID,
                UInt32(MemoryLayout<AudioObjectID>.size)
            )
            if status != noErr {
                throw CoreAudioError.status(status, "Failed to select microphone input device")
            }
        }

        // Passing format: nil uses the hardware's native input format, preventing format mismatch crashes
        // (especially important if AirPods switch between 16kHz/24kHz HFP and 48kHz).
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
            guard buffer.frameLength > 0 else { return }
            onBuffer(buffer)
        }

        engine.prepare()
        try engine.start()

        self.engine = engine
        self.isRunning = true

        // Handle hardware format changes (e.g., Bluetooth profile switches) gracefully
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            guard let self, self.isRunning, let handler = self.currentHandler else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                self.restartAfterConfigChange(handler: handler)
            }
        }
    }

    private func restartAfterConfigChange(handler: @escaping BufferHandler) {
        tearDownEngineOnly()
        // Brief pause for Core Audio route to settle
        Thread.sleep(forTimeInterval: 0.15)
        guard isRunning else { return }
        try? startEngine(deviceID: currentDeviceID, onBuffer: handler)
    }

    private func tearDownEngineOnly() {
        if let observer = configObserver {
            NotificationCenter.default.removeObserver(observer)
            configObserver = nil
        }
        if let engine = engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            self.engine = nil
        }
    }

    func stop() {
        isRunning = false
        tearDownEngineOnly()
        currentHandler = nil
        currentDeviceID = nil
    }
}
