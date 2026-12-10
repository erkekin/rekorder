import Foundation
import CoreAudio

@MainActor
final class AudioDeviceMonitor: ObservableObject {
    @Published private(set) var inputDevices: [AudioDeviceInfo] = []
    @Published private(set) var defaultOutputDevice: AudioDeviceInfo?
    @Published private(set) var defaultInputDevice: AudioDeviceInfo?

    private var listenerBlocks: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    init() {
        refreshDevices()
        installListeners()
    }

    deinit {
        let systemID = CoreAudioHelpers.systemObjectID
        for (address, block) in listenerBlocks {
            var mutableAddress = address
            AudioObjectRemovePropertyListenerBlock(systemID, &mutableAddress, DispatchQueue.main, block)
        }
    }

    func refreshDevices() {
        let allDevices = CoreAudioHelpers.getAllDeviceIDs()
            .compactMap { CoreAudioHelpers.deviceInfo(for: $0) }

        inputDevices = allDevices
            .filter { $0.hasInput }
            .sorted { lhs, rhs in
                if lhs.isBuiltIn != rhs.isBuiltIn { return lhs.isBuiltIn }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }

        if let outID = CoreAudioHelpers.getDefaultOutputDeviceID() {
            defaultOutputDevice = CoreAudioHelpers.deviceInfo(for: outID)
        } else {
            defaultOutputDevice = nil
        }

        if let inID = CoreAudioHelpers.getDefaultInputDeviceID() {
            defaultInputDevice = CoreAudioHelpers.deviceInfo(for: inID)
        } else {
            defaultInputDevice = nil
        }
    }

    /// Picks the best microphone for the user's current setup.
    /// When AirPods/Bluetooth output is active and `preferNonBluetoothMic` is enabled,
    /// avoids selecting the Bluetooth mic so AirPods stay in high-quality A2DP stereo mode.
    func recommendedMic(
        selectedUID: String,
        preferNonBluetoothWhenOnBluetoothOutput: Bool
    ) -> AudioDeviceInfo? {
        if !selectedUID.isEmpty, let match = inputDevices.first(where: { $0.uid == selectedUID }) {
            return match
        }

        if preferNonBluetoothWhenOnBluetoothOutput,
           defaultOutputDevice?.isBluetooth == true {
            if let builtIn = inputDevices.first(where: { $0.isBuiltIn }) {
                return builtIn
            }
            if let wired = inputDevices.first(where: { !$0.isBluetooth }) {
                return wired
            }
        }

        return defaultInputDevice ?? inputDevices.first
    }

    private func installListeners() {
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice
        ]

        let systemID = CoreAudioHelpers.systemObjectID
        for selector in selectors {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.refreshDevices()
                }
            }
            let status = AudioObjectAddPropertyListenerBlock(systemID, &address, DispatchQueue.main, block)
            if status == noErr {
                listenerBlocks.append((address, block))
            }
        }
    }
}
