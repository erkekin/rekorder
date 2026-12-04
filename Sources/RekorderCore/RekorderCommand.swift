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

public enum RekorderCommand {
    public static let usage = """
    rekorder - query recordings made with the Rekorder app

    USAGE
      rekorder <command> [options]

    COMMANDS
      last                 Show the most recent recording and its audio files
      list                 List recordings, newest first
      help                 Show this help

    OPTIONS
      --json               Print machine-readable JSON
      --limit <n>          With list: show at most n recordings
      --dir <path>         Look in this folder instead of the one set in the app

    A recording made with separate tracks has several files: main (the merged or
    only track), system (system audio) and microphone.
    """

    public static func run(_ arguments: [String]) -> RekorderCommandResult {
        var remaining = arguments
        var json = false
        var limit: Int?
        var directory: URL?

        func takeValue(after flag: String) -> String? {
            guard let index = remaining.firstIndex(of: flag) else { return nil }
            remaining.remove(at: index)
            guard index < remaining.count else { return "" }
            return remaining.remove(at: index)
        }

        if let index = remaining.firstIndex(of: "--json") {
            remaining.remove(at: index)
            json = true
        }
        if let value = takeValue(after: "--limit") {
            guard let parsed = Int(value), parsed > 0 else {
                return .failure("--limit needs a positive number.", exitCode: 2)
            }
            limit = parsed
        }
        if let value = takeValue(after: "--dir") {
            guard !value.isEmpty else {
                return .failure("--dir needs a folder path.", exitCode: 2)
            }
            directory = URL(fileURLWithPath: (value as NSString).expandingTildeInPath, isDirectory: true)
        }

        guard let command = remaining.first else {
            return .success(usage)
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
            return .failure("Unknown command: \(command)\n\n\(usage)", exitCode: 2)
        }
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

    static func formatDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = Int(duration.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%02d:%02d", minutes, seconds)
    }
}
