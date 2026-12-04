import Foundation

public struct ControlRequest: Codable, Equatable, Sendable {
    public enum Command: String, Codable, Sendable, CaseIterable {
        case status
        case start
        case stop
        case pause
        case resume
    }

    public var command: Command

    public init(command: Command) {
        self.command = command
    }
}

public struct ControlResponse: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case idle
        case recording
        case paused
    }

    public var running: Bool
    public var ok: Bool
    public var message: String
    public var state: State?
    public var elapsed: Double?
    public var meeting: String?
    public var lastRecording: String?

    public init(
        running: Bool = true,
        ok: Bool,
        message: String,
        state: State? = nil,
        elapsed: Double? = nil,
        meeting: String? = nil,
        lastRecording: String? = nil
    ) {
        self.running = running
        self.ok = ok
        self.message = message
        self.state = state
        self.elapsed = elapsed
        self.meeting = meeting
        self.lastRecording = lastRecording
    }

    public static let notRunning = ControlResponse(running: false, ok: false, message: "Rekorder is not running.")
}

public enum ControlError: LocalizedError, Equatable {
    case notRunning
    case alreadyRunning
    case notPermitted
    case socketPathTooLong(String)
    case system(String, Int32)
    case invalidMessage

    public var errorDescription: String? {
        switch self {
        case .notRunning:
            return "Rekorder is not running."
        case .alreadyRunning:
            return "Another copy of Rekorder is already listening for commands."
        case .notPermitted:
            return "This shell is not allowed to talk to the Rekorder app, probably because it is sandboxed. Run the command outside the sandbox."
        case .socketPathTooLong(let path):
            return "The control socket path is too long: \(path)"
        case .system(let operation, let code):
            return "\(operation) failed: \(String(cString: strerror(code)))"
        case .invalidMessage:
            return "Rekorder sent a reply that could not be read."
        }
    }
}

public enum ControlSocketPath {
    public static var `default`: String {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("Rekorder/control.sock").path
    }
}
