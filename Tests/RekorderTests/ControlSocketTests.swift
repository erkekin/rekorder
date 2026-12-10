import XCTest
@testable import RekorderCore

final class ControlSocketTests: XCTestCase {
    private var socketPath: String!
    private var servers: [ControlServer] = []

    override func setUp() {
        socketPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("rk-\(UUID().uuidString.prefix(8)).sock").path
    }

    override func tearDown() {
        servers.forEach { $0.stop() }
        servers = []
        unlink(socketPath)
    }

    @discardableResult
    private func startServer(_ handler: @escaping ControlServer.Handler) throws -> ControlServer {
        let server = ControlServer(path: socketPath, handler: handler)
        do {
            try server.start()
        } catch ControlError.notPermitted {
            throw XCTSkip("This environment does not allow Unix domain sockets (sandboxed shell).")
        }
        servers.append(server)
        return server
    }

    private func requireSockets() throws {
        try startServer { _ in ControlResponse(ok: true, message: "probe") }.stop()
        servers = []
    }

    private func environment(launchApp: @escaping () -> Bool = { false }) -> RekorderEnvironment {
        RekorderEnvironment(socketPath: socketPath, launchApp: launchApp, launchTimeout: 3)
    }

    func testRequestReachesHandlerAndReplyComesBack() throws {
        try startServer { request in
            ControlResponse(ok: true, message: "got \(request.command.rawValue)", state: .recording, elapsed: 12.5)
        }

        let response = try ControlClient.send(ControlRequest(command: .pause), socketPath: socketPath)

        XCTAssertEqual(response, ControlResponse(ok: true, message: "got pause", state: .recording, elapsed: 12.5))
    }

    func testServerAnswersSeveralRequestsInARow() throws {
        try startServer { request in
            try? await Task.sleep(for: .milliseconds(20))
            return ControlResponse(ok: true, message: request.command.rawValue)
        }

        for command in ControlRequest.Command.allCases {
            XCTAssertEqual(try ControlClient.send(ControlRequest(command: command), socketPath: socketPath).message, command.rawValue)
        }
    }

    func testClientReportsNotRunningWhenNothingListens() {
        XCTAssertThrowsError(try ControlClient.send(ControlRequest(command: .status), socketPath: socketPath)) { error in
            XCTAssertEqual(error as? ControlError, .notRunning)
        }
    }

    func testStoppedServerLooksNotRunning() throws {
        let server = try startServer { _ in ControlResponse(ok: true, message: "hi") }
        server.stop()

        XCTAssertThrowsError(try ControlClient.send(ControlRequest(command: .status), socketPath: socketPath)) { error in
            XCTAssertEqual(error as? ControlError, .notRunning)
        }
    }

    func testServerReplacesAStaleSocketFile() throws {
        try Data().write(to: URL(fileURLWithPath: socketPath))

        try startServer { _ in ControlResponse(ok: true, message: "fresh") }

        XCTAssertEqual(try ControlClient.send(ControlRequest(command: .status), socketPath: socketPath).message, "fresh")
    }

    func testSocketFileIsPrivateToTheUser() throws {
        try startServer { _ in ControlResponse(ok: true, message: "hi") }

        let permissions = try FileManager.default.attributesOfItem(atPath: socketPath)[.posixPermissions] as? NSNumber
        XCTAssertEqual(permissions?.intValue, 0o600)
    }

    func testSecondServerOnTheSamePathIsRefused() throws {
        try startServer { _ in ControlResponse(ok: true, message: "first") }

        let second = ControlServer(path: socketPath) { _ in ControlResponse(ok: true, message: "second") }
        XCTAssertThrowsError(try second.start()) { error in
            XCTAssertEqual(error as? ControlError, .alreadyRunning)
        }
        XCTAssertEqual(try ControlClient.send(ControlRequest(command: .status), socketPath: socketPath).message, "first")
    }

    func testOverlongSocketPathIsRejected() {
        let longPath = "/tmp/" + String(repeating: "x", count: 200) + ".sock"
        XCTAssertThrowsError(try ControlClient.send(ControlRequest(command: .status), socketPath: longPath)) { error in
            XCTAssertEqual(error as? ControlError, .socketPathTooLong(longPath))
        }
    }

    func testStatusWhenAppIsNotRunning() throws {
        let plain = RekorderCommand.run(["status"], environment: environment())
        XCTAssertEqual(plain, RekorderCommandResult(output: "Rekorder is not running.", errorOutput: "", exitCode: 0))

        let json = RekorderCommand.run(["status", "--json"], environment: environment())
        let decoded = try JSONDecoder().decode(ControlResponse.self, from: Data(json.output.utf8))
        XCTAssertEqual(decoded, .notRunning)
    }

    func testStopWhenAppIsNotRunningFailsWithoutLaunching() {
        var launches = 0
        let result = RekorderCommand.run(["stop"], environment: environment(launchApp: { launches += 1; return true }))

        XCTAssertEqual(result.exitCode, 3)
        XCTAssertEqual(result.errorOutput, "Rekorder is not running.")
        XCTAssertEqual(launches, 0)
    }

    func testStartLaunchesTheAppWhenItIsNotRunning() throws {
        try requireSockets()
        var launches = 0
        let result = RekorderCommand.run(["start"], environment: environment(launchApp: {
            launches += 1
            _ = try? self.startServer { request in
                ControlResponse(ok: true, message: "Recording started.", state: .recording, elapsed: 0)
            }
            return true
        }))

        XCTAssertEqual(launches, 1)
        XCTAssertEqual(result, RekorderCommandResult(output: "Recording started.", errorOutput: "", exitCode: 0))
    }

    func testStartFailsWhenTheAppCannotBeLaunched() {
        let result = RekorderCommand.run(["start"], environment: environment(launchApp: { false }))

        XCTAssertEqual(result.exitCode, 3)
        XCTAssertEqual(result.errorOutput, "Rekorder is not running and could not be opened.")
    }

    func testStatusPrintsStateMeetingAndLastRecording() throws {
        try startServer { _ in
            ControlResponse(
                ok: true,
                message: "Recording (02:15).",
                state: .recording,
                elapsed: 135,
                meeting: "Slack",
                lastRecording: "/tmp/last.m4a"
            )
        }

        let result = RekorderCommand.run(["status"], environment: environment())

        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.output, "Recording (02:15).\nMeeting detected: Slack\nLast recording: /tmp/last.m4a")
    }

    func testRefusedCommandExitsWithOneAndKeepsJSONOnStandardOutput() throws {
        try startServer { _ in ControlResponse(ok: false, message: "Not recording.", state: .idle, elapsed: 0) }

        let plain = RekorderCommand.run(["pause"], environment: environment())
        XCTAssertEqual(plain, RekorderCommandResult(output: "", errorOutput: "Not recording.", exitCode: 1))

        let json = RekorderCommand.run(["pause", "--json"], environment: environment())
        XCTAssertEqual(json.exitCode, 1)
        XCTAssertEqual(try JSONDecoder().decode(ControlResponse.self, from: Data(json.output.utf8)).message, "Not recording.")
    }
}
