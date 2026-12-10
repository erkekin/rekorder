import Foundation

public enum RekorderDefaults {
    public static let bundleIdentifier = "com.rekorder.macapp"
    public static let outputDirectoryKey = "rekorder.outputDirectory"

    public static var defaultOutputDirectory: URL {
        let musicDir = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
        return musicDir.appendingPathComponent("Rekorder", isDirectory: true)
    }

    public static func outputDirectoryConfiguredInApp() -> URL {
        if let path = UserDefaults(suiteName: bundleIdentifier)?.string(forKey: outputDirectoryKey), !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return defaultOutputDirectory
    }
}
