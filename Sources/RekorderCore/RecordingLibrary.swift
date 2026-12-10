import Foundation
import AVFoundation

public struct RecordingFile: Hashable, Sendable {
    public let url: URL
    public let name: String
    public let createdAt: Date
    public let fileSize: Int64
    public let duration: TimeInterval

    public init(url: URL, name: String, createdAt: Date, fileSize: Int64, duration: TimeInterval) {
        self.url = url
        self.name = name
        self.createdAt = createdAt
        self.fileSize = fileSize
        self.duration = duration
    }
}

public struct Recording: Codable, Hashable, Sendable {
    public struct File: Codable, Hashable, Sendable {
        public enum Role: String, Codable, Sendable, CaseIterable {
            case main
            case system
            case microphone

            var fileNameSuffix: String? {
                switch self {
                case .main: return nil
                case .system: return " (System)"
                case .microphone: return " (Mic)"
                }
            }
        }

        public let role: Role
        public let path: String
        public let bytes: Int64
    }

    public let name: String
    public let startedAt: Date
    public let duration: TimeInterval
    public let files: [File]
}

public enum RecordingLibrary {
    public static let audioExtensions: Set<String> = ["m4a", "wav", "aac", "mp3", "caf", "aiff"]

    public static func files(in directory: URL) -> [RecordingFile] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return [] }

        let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var results: [RecordingFile] = []
        for case let fileURL as URL in enumerator {
            guard audioExtensions.contains(fileURL.pathExtension.lowercased()) else { continue }
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { continue }

            results.append(RecordingFile(
                url: fileURL,
                name: fileURL.deletingPathExtension().lastPathComponent,
                createdAt: values.creationDate ?? values.contentModificationDate ?? Date(),
                fileSize: Int64(values.fileSize ?? 0),
                duration: audioDuration(at: fileURL)
            ))
        }

        return results.sorted { $0.createdAt > $1.createdAt }
    }

    public static func recordings(in directory: URL) -> [Recording] {
        group(files(in: directory))
    }

    static func group(_ files: [RecordingFile]) -> [Recording] {
        struct Key: Hashable {
            let directory: String
            let name: String
        }

        var order: [Key] = []
        var grouped: [Key: [(role: Recording.File.Role, file: RecordingFile)]] = [:]

        for file in files {
            let role = Recording.File.Role.allCases.first { role in
                role.fileNameSuffix.map(file.name.hasSuffix) ?? false
            } ?? .main
            let baseName = role.fileNameSuffix.map { String(file.name.dropLast($0.count)) } ?? file.name
            let key = Key(directory: file.url.deletingLastPathComponent().path, name: baseName)
            if grouped[key] == nil {
                order.append(key)
            }
            grouped[key, default: []].append((role, file))
        }

        let roleOrder = Recording.File.Role.allCases
        return order.compactMap { key -> Recording? in
            guard let members = grouped[key], !members.isEmpty else { return nil }
            let sorted = members.sorted {
                (roleOrder.firstIndex(of: $0.role) ?? 0, $0.file.url.path) < (roleOrder.firstIndex(of: $1.role) ?? 0, $1.file.url.path)
            }
            return Recording(
                name: key.name,
                startedAt: members.map(\.file.createdAt).min() ?? Date(),
                duration: members.map(\.file.duration).max() ?? 0,
                files: sorted.map { Recording.File(role: $0.role, path: $0.file.url.path, bytes: $0.file.fileSize) }
            )
        }
        .sorted { ($0.startedAt, $0.name) > ($1.startedAt, $1.name) }
    }

    static func audioDuration(at url: URL) -> TimeInterval {
        if let audioFile = try? AVAudioFile(forReading: url) {
            let sampleRate = audioFile.fileFormat.sampleRate
            if sampleRate > 0 {
                return Double(audioFile.length) / sampleRate
            }
        }
        return 0
    }
}
