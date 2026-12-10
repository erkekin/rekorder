import Foundation

public struct RekorderCommandResult: Equatable {
    public var output: String
    public var errorOutput: String
    public var exitCode: Int32

    static func success(_ output: String) -> RekorderCommandResult {
        RekorderCommandResult(output: output, errorOutput: "", exitCode: 0)
    }

    static func failure(_ message: String, exitCode: Int32) -> RekorderCommandResult {
        RekorderCommandResult(output: "", errorOutput: message, exitCode: exitCode)
    }
}

public struct RekorderEnvironment {
    public var socketPath: String
    public var launchApp: () -> Bool
    public var launchTimeout: TimeInterval

    public init(socketPath: String, launchApp: @escaping () -> Bool, launchTimeout: TimeInterval = 15) {
        self.socketPath = socketPath
        self.launchApp = launchApp
        self.launchTimeout = launchTimeout
    }

    public static var live: RekorderEnvironment {
        RekorderEnvironment(socketPath: ControlSocketPath.default, launchApp: launchInstalledApp)
    }

    private static func launchInstalledApp() -> Bool {
        var arguments = ["-g", "-b", RekorderDefaults.bundleIdentifier]
        if let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            var url = executable
            while url.path != "/" {
                if url.pathExtension == "app" {
                    arguments = ["-g", url.path]
                    break
                }
                url.deleteLastPathComponent()
            }
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}

public enum RekorderCommand {
    public static let usage = """
    rekorder - control the Rekorder app and query its recordings

    USAGE
      rekorder <command> [options]

    RECORDINGS (work without the app running)
      last                 Show the most recent recording and its audio files
      list                 List recordings, newest first

    CONTROL (talk to the running app)
      status               Show whether Rekorder is running and what it is doing
      start                Start recording; opens Rekorder first if needed
      stop                 Stop recording and report the saved file
      pause                Pause the current recording
      resume               Resume a paused recording

      help                 Show this help

    OPTIONS
      --json               Print machine-readable JSON
      --limit <n>          With list: show at most n recordings
      --dir <path>         With last and list: look in this folder instead of
                           the one set in the app

    EXIT CODES
      0 success, 1 the command could not be carried out, 2 usage error,
      3 Rekorder is not running

    A recording made with separate tracks has several files: main (the merged or
    only track), system (system audio) and microphone.
    """

    public static func run(_ arguments: [String], environment: RekorderEnvironment = .live) -> RekorderCommandResult {
        if arguments.isEmpty {
            return .success(usage)
        }

        var remaining: [String] = []
        var json = false
        var limit: Int?
        var directory: URL?

        var index = 0
        while index < arguments.count {
            let arg = arguments[index]
            switch arg {
            case "--json":
                json = true
                index += 1
            case "--limit":
                guard index + 1 < arguments.count,
                      let parsed = Int(arguments[index + 1]),
                      parsed > 0 else {
                    return .failure("--limit needs a positive number.", exitCode: 2)
                }
                limit = parsed
                index += 2
            case "--dir":
                guard index + 1 < arguments.count else {
                    return .failure("--dir needs a folder path.", exitCode: 2)
                }
                let value = arguments[index + 1]
                guard !value.isEmpty, !value.hasPrefix("-") else {
                    return .failure("--dir needs a folder path.", exitCode: 2)
                }
                directory = URL(fileURLWithPath: (value as NSString).expandingTildeInPath, isDirectory: true)
                index += 2
            default:
                remaining.append(arg)
                index += 1
            }
        }

        guard let command = remaining.first else {
            if directory != nil {
                return .failure("--dir needs a folder path.", exitCode: 2)
            }
            return .failure("Missing command.\n\n\(usage)", exitCode: 2)
        }
        guard remaining.count == 1 else {
            return .failure("Unexpected argument: \(remaining[1])\n\n\(usage)", exitCode: 2)
        }

        switch command {
        case "help", "--help", "-h":
            return .success(usage)
        case "list":
            let folder = directory ?? RekorderDefaults.outputDirectoryConfiguredInApp()
            var recordings = RecordingLibrary.recordings(in: folder)
            if let limit {
                recordings = Array(recordings.prefix(limit))
            }
            if json {
                return .success(encode(recordings))
            }
            guard !recordings.isEmpty else {
                return .success("No recordings in \(folder.path)")
            }
            return .success(recordings.map { describe($0, includeRoles: false) }.joined(separator: "\n"))
        case "last":
            let folder = directory ?? RekorderDefaults.outputDirectoryConfiguredInApp()
            guard let recording = RecordingLibrary.recordings(in: folder).first else {
                return .failure("No recordings in \(folder.path)", exitCode: 1)
            }
            return .success(json ? encode(recording) : describe(recording, includeRoles: true))
        default:
            guard let controlCommand = ControlRequest.Command(rawValue: command) else {
                return .failure("Unknown command: \(command)\n\n\(usage)", exitCode: 2)
            }
            return control(controlCommand, json: json, environment: environment)
        }
    }

    private static func control(
        _ command: ControlRequest.Command,
        json: Bool,
        environment: RekorderEnvironment
    ) -> RekorderCommandResult {
        let request = ControlRequest(command: command)
        let timeout: TimeInterval = command == .start ? 120 : 10

        func send() throws -> ControlResponse {
            try ControlClient.send(request, socketPath: environment.socketPath, timeout: timeout)
        }

        let response: ControlResponse
        do {
            do {
                response = try send()
            } catch ControlError.notRunning where command == .start {
                guard environment.launchApp(), waitForApp(environment) else {
                    throw ControlError.notRunning
                }
                response = try send()
            }
        } catch ControlError.notRunning {
            if command == .status {
                return .success(json ? encode(ControlResponse.notRunning) : ControlResponse.notRunning.message)
            }
            let message = command == .start
                ? "Rekorder is not running and could not be opened."
                : "Rekorder is not running."
            return RekorderCommandResult(
                output: json ? encode(ControlResponse(running: false, ok: false, message: message)) : "",
                errorOutput: json ? "" : message,
                exitCode: 3
            )
        } catch {
            return .failure(error.localizedDescription, exitCode: 1)
        }

        if json {
            return RekorderCommandResult(output: encode(response), errorOutput: "", exitCode: response.ok ? 0 : 1)
        }
        let text = describe(response, includeDetails: command == .status)
        return response.ok ? .success(text) : .failure(text, exitCode: 1)
    }

    private static func waitForApp(_ environment: RekorderEnvironment) -> Bool {
        let deadline = Date().addingTimeInterval(environment.launchTimeout)
        repeat {
            if (try? ControlClient.send(ControlRequest(command: .status), socketPath: environment.socketPath, timeout: 2)) != nil {
                return true
            }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        return false
    }

    static func describe(_ response: ControlResponse, includeDetails: Bool) -> String {
        var lines = [response.message]
        if includeDetails, let meeting = response.meeting {
            lines.append("Meeting detected: \(meeting)")
        }
        if let lastRecording = response.lastRecording {
            lines.append("Last recording: \(lastRecording)")
        }
        return lines.joined(separator: "\n")
    }

    static func encode<Value: Encodable>(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }

    static func describe(_ recording: Recording, includeRoles: Bool) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm"

        let bytes = recording.files.reduce(0) { $0 + $1.bytes }
        let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        var lines = ["\(dateFormatter.string(from: recording.startedAt))  \(formatDuration(recording.duration))  \(size)  \(recording.name)"]
        for file in recording.files {
            lines.append(includeRoles ? "  \(file.role.rawValue): \(file.path)" : "  \(file.path)")
        }
        return lines.joined(separator: "\n")
    }

    public static func formatDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = Int(duration.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%02d:%02d", minutes, seconds)
    }
}
