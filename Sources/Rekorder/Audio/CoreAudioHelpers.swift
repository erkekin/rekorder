import Foundation
import CoreAudio

enum CoreAudioError: LocalizedError {
    case status(OSStatus, String)
    case missingProperty(String)
    case unsupportedFormat(String)

    var errorDescription: String? {
        switch self {
        case .status(let code, let context):
            return "\(context) (Core Audio error \(code))"
        case .missingProperty(let context):
            return "Missing Core Audio property: \(context)"
        case .unsupportedFormat(let context):
            return "Unsupported audio format: \(context)"
        }
    }
}

enum CoreAudioHelpers {
    static let systemObjectID = AudioObjectID(kAudioObjectSystemObject)

    static func getPropertyDataSize(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) throws -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element
        )
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &size)
        guard status == noErr else {
            throw CoreAudioError.status(status, "Failed to get property size for selector \(selector)")
        }
        return size
    }

    static func getProperty<T>(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain,
        defaultValue: T
    ) throws -> T {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element
        )
        var value = defaultValue
        var size = UInt32(MemoryLayout<T>.size)
        let status: OSStatus = withUnsafeMutableBytes(of: &value) { rawBuffer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, rawBuffer.baseAddress!)
        }
        guard status == noErr else {
            throw CoreAudioError.status(status, "Failed to read property \(selector)")
        }
        return value
    }

    static func getCFStringProperty(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element
        )
        var cfString: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &cfString)
        guard status == noErr, let str = cfString?.takeRetainedValue() else {
            return nil
        }
        return str as String
    }

    static func getProcessObjectID(for pid: pid_t) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pidValue = pid
        var processObjectID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            systemObjectID,
            &address,
            UInt32(MemoryLayout<pid_t>.size),
            &pidValue,
            &size,
            &processObjectID
        )
        guard status == noErr, processObjectID != kAudioObjectUnknown else {
            return nil
        }
        return processObjectID
    }

    static func getTapStreamDescription(tapID: AudioObjectID) throws -> AudioStreamBasicDescription {
        try getProperty(
            objectID: tapID,
            selector: kAudioTapPropertyFormat,
            defaultValue: AudioStreamBasicDescription()
        )
    }

    static func getDefaultOutputDeviceID() -> AudioObjectID? {
        try? getProperty(
            objectID: systemObjectID,
            selector: kAudioHardwarePropertyDefaultOutputDevice,
            defaultValue: AudioObjectID(kAudioObjectUnknown)
        )
    }

    static func getDefaultInputDeviceID() -> AudioObjectID? {
        try? getProperty(
            objectID: systemObjectID,
            selector: kAudioHardwarePropertyDefaultInputDevice,
            defaultValue: AudioObjectID(kAudioObjectUnknown)
        )
    }

    static func getAllDeviceIDs() -> [AudioObjectID] {
        getObjectIDs(objectID: systemObjectID, selector: kAudioHardwarePropertyDevices)
    }

    static func getProcessObjectIDs() -> [AudioObjectID] {
        getObjectIDs(objectID: systemObjectID, selector: kAudioHardwarePropertyProcessObjectList)
    }

    static func getInputStreamDescription(deviceID: AudioObjectID) throws -> AudioStreamBasicDescription {
        guard let streamID = getObjectIDs(
            objectID: deviceID,
            selector: kAudioDevicePropertyStreams,
            scope: kAudioDevicePropertyScopeInput
        ).first else {
            throw CoreAudioError.missingProperty("The selected microphone has no input stream.")
        }
        return try getProperty(
            objectID: streamID,
            selector: kAudioStreamPropertyVirtualFormat,
            defaultValue: AudioStreamBasicDescription()
        )
    }

    static func processPID(for processObjectID: AudioObjectID) -> pid_t? {
        try? getProperty(objectID: processObjectID, selector: kAudioProcessPropertyPID, defaultValue: pid_t(-1))
    }

    static func processBundleID(for processObjectID: AudioObjectID) -> String? {
        getCFStringProperty(objectID: processObjectID, selector: kAudioProcessPropertyBundleID)
    }

    static func processIsRunningInput(_ processObjectID: AudioObjectID) -> Bool {
        let running = try? getProperty(
            objectID: processObjectID,
            selector: kAudioProcessPropertyIsRunningInput,
            defaultValue: UInt32(0)
        )
        return (running ?? 0) != 0
    }

    private static func getObjectIDs(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> [AudioObjectID] {
        guard let size = try? getPropertyDataSize(objectID: objectID, selector: selector, scope: scope), size > 0 else {
            return []
        }

        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var objectIDs = Array(repeating: AudioObjectID(kAudioObjectUnknown), count: count)
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var mutableSize = size
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &mutableSize, &objectIDs)
        guard status == noErr else { return [] }
        return Array(objectIDs.prefix(Int(mutableSize) / MemoryLayout<AudioObjectID>.size))
    }

    static func deviceHasStreams(deviceID: AudioObjectID, scope: AudioObjectPropertyScope) -> Bool {
        guard let size = try? getPropertyDataSize(
            objectID: deviceID,
            selector: kAudioDevicePropertyStreams,
            scope: scope
        ) else {
            return false
        }
        return size > 0
    }

    static func deviceInfo(for deviceID: AudioObjectID) -> AudioDeviceInfo? {
        guard deviceID != kAudioObjectUnknown else { return nil }
        guard let uid = getCFStringProperty(objectID: deviceID, selector: kAudioDevicePropertyDeviceUID),
              let name = getCFStringProperty(objectID: deviceID, selector: kAudioObjectPropertyName) else {
            return nil
        }

        // Skip our own private aggregate device if ever enumerated
        if uid.hasPrefix("com.rekorder.tap-aggregate.") {
            return nil
        }

        let transportType = (try? getProperty(
            objectID: deviceID,
            selector: kAudioDevicePropertyTransportType,
            defaultValue: UInt32(0)
        )) ?? 0

        let sampleRate = (try? getProperty(
            objectID: deviceID,
            selector: kAudioDevicePropertyNominalSampleRate,
            defaultValue: Double(48_000)
        )) ?? 48_000

        let hasInput = deviceHasStreams(deviceID: deviceID, scope: kAudioDevicePropertyScopeInput)
        let hasOutput = deviceHasStreams(deviceID: deviceID, scope: kAudioDevicePropertyScopeOutput)

        return AudioDeviceInfo(
            id: deviceID,
            uid: uid,
            name: name,
            transportType: transportType,
            hasInput: hasInput,
            hasOutput: hasOutput,
            sampleRate: sampleRate
        )
    }
}
