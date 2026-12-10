import Foundation
import AppKit

enum CLIInstallStatus: Equatable {
    case installed(path: String)
    case outdated(path: String, target: String)
    case notInstalled
    case unavailable
}

enum CLIInstaller {
    private static let candidateInstallPaths = [
        "/opt/homebrew/bin/rekorder",
        "/usr/local/bin/rekorder",
        "\(FileManager.default.homeDirectoryForCurrentUser.path)/.local/bin/rekorder"
    ]

    static var bundledCLIURL: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/rekorder")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    static func currentStatus() -> CLIInstallStatus {
        guard let bundledURL = bundledCLIURL else {
            return .unavailable
        }
        let expectedPath = bundledURL.resolvingSymlinksInPath().path

        for candidate in candidateInstallPaths {
            let fm = FileManager.default
            guard fm.fileExists(atPath: candidate) || (try? fm.attributesOfItem(atPath: candidate)) != nil else {
                continue
            }
            let resolved = URL(fileURLWithPath: candidate).resolvingSymlinksInPath().path
            if resolved == expectedPath {
                return .installed(path: candidate)
            }
            return .outdated(path: candidate, target: resolved)
        }
        return .notInstalled
    }

    static func install() -> Result<String, Error> {
        guard let bundledURL = bundledCLIURL else {
            return .failure(NSError(
                domain: "RekorderCLIInstaller",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Bundled rekorder CLI was not found inside Rekorder.app."]
            ))
        }

        let fm = FileManager.default

        // Prefer a writable bin directory on PATH (no password prompt needed)
        for candidate in candidateInstallPaths {
            let dir = URL(fileURLWithPath: candidate).deletingLastPathComponent().path
            if fm.fileExists(atPath: dir), fm.isWritableFile(atPath: dir) {
                do {
                    if fm.fileExists(atPath: candidate) || (try? fm.attributesOfItem(atPath: candidate)) != nil {
                        try fm.removeItem(atPath: candidate)
                    }
                    try fm.createSymbolicLink(atPath: candidate, withDestinationPath: bundledURL.path)
                    return .success(candidate)
                } catch {
                    return .failure(error)
                }
            }
        }

        // Fall back to /usr/local/bin/rekorder with macOS admin privileges prompt
        let fallbackPath = "/usr/local/bin/rekorder"
        let escapedSrc = shellEscape(bundledURL.path)
        let escapedDst = shellEscape(fallbackPath)
        let script = "do shell script \"mkdir -p /usr/local/bin && ln -sf \(escapedSrc) \(escapedDst)\" with administrator privileges"
        return runAppleScript(script).map { _ in fallbackPath }
    }

    static func uninstall(at path: String) -> Result<Void, Error> {
        let fm = FileManager.default
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
        if fm.isWritableFile(atPath: dir) {
            do {
                try fm.removeItem(atPath: path)
                return .success(())
            } catch {
                return .failure(error)
            }
        }

        let escapedPath = shellEscape(path)
        let script = "do shell script \"rm -f \(escapedPath)\" with administrator privileges"
        return runAppleScript(script).map { _ in () }
    }

    private static func runAppleScript(_ source: String) -> Result<Void, Error> {
        var errorDict: NSDictionary?
        guard let script = NSAppleScript(source: source) else {
            return .failure(NSError(
                domain: "RekorderCLIInstaller",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Could not initialize installer script."]
            ))
        }
        script.executeAndReturnError(&errorDict)
        if let errorDict {
            let message = (errorDict[NSAppleScript.errorMessage] as? String) ?? "Installation cancelled."
            return .failure(NSError(
                domain: "RekorderCLIInstaller",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: message]
            ))
        }
        return .success(())
    }

    private static func shellEscape(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
