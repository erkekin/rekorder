import XCTest
@testable import RekorderCore

final class RekorderCommandTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("rekorder-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    @discardableResult
    private func makeFile(_ relativePath: String, created: TimeInterval, bytes: Int = 10) throws -> URL {
        let url = folder.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0, count: bytes).write(to: url)
        try FileManager.default.setAttributes(
            [.creationDate: Date(timeIntervalSince1970: created)],
            ofItemAtPath: url.path
        )
        return url
    }

    private func decode<Value: Decodable>(_ type: Value.Type, from output: String) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: Data(output.utf8))
    }

    func testSeparateTracksAreGroupedIntoOneRecording() throws {
        try makeFile("2026-12-04/Standup.m4a", created: 1_000, bytes: 30)
        try makeFile("2026-12-04/Standup (System).m4a", created: 1_001, bytes: 20)
        try makeFile("2026-12-04/Standup (Mic).m4a", created: 1_002, bytes: 10)

        let recordings = RecordingLibrary.recordings(in: folder)

        XCTAssertEqual(recordings.count, 1)
        XCTAssertEqual(recordings[0].name, "Standup")
        XCTAssertEqual(recordings[0].startedAt, Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(recordings[0].files.map(\.role), [.main, .system, .microphone])
        XCTAssertEqual(recordings[0].files.map(\.bytes), [30, 20, 10])
    }

    func testRecordingsAreNewestFirstAndSameNameInOtherFolderStaysSeparate() throws {
        try makeFile("2026-12-03/Standup.m4a", created: 1_000)
        try makeFile("2026-12-04/Standup.m4a", created: 5_000)
        try makeFile("2026-12-04/Retro.wav", created: 3_000)

        let recordings = RecordingLibrary.recordings(in: folder)

        XCTAssertEqual(recordings.map(\.name), ["Standup", "Retro", "Standup"])
        XCTAssertTrue(recordings[0].files[0].path.contains("2026-12-04"))
        XCTAssertTrue(recordings[2].files[0].path.contains("2026-12-03"))
    }

    func testNonAudioAndHiddenFilesAreIgnored() throws {
        try makeFile("notes.txt", created: 1_000)
        try makeFile(".hidden.m4a", created: 1_000)
        try makeFile("Call.m4a", created: 1_000)

        XCTAssertEqual(RecordingLibrary.recordings(in: folder).map(\.name), ["Call"])
    }

    func testLastPrintsNewestRecordingAsJSON() throws {
        try makeFile("Old.m4a", created: 1_000)
        let newest = try makeFile("New (System).m4a", created: 9_000, bytes: 42)

        let result = RekorderCommand.run(["last", "--json", "--dir", folder.path])

        XCTAssertEqual(result.exitCode, 0)
        let recording = try decode(Recording.self, from: result.output)
        XCTAssertEqual(recording.name, "New")
        XCTAssertEqual(recording.files.count, 1)
        XCTAssertEqual(recording.files[0].role, .system)
        XCTAssertEqual(recording.files[0].bytes, 42)
        XCTAssertEqual(
            URL(fileURLWithPath: recording.files[0].path).resolvingSymlinksInPath(),
            newest.resolvingSymlinksInPath()
        )
    }

    func testLastFailsWhenThereAreNoRecordings() {
        let result = RekorderCommand.run(["last", "--dir", folder.path])

        XCTAssertEqual(result.exitCode, 1)
        XCTAssertTrue(result.errorOutput.contains("No recordings"))
        XCTAssertTrue(result.output.isEmpty)
    }

    func testListHonoursLimitAndPrintsAnEmptyJSONArrayWhenEmpty() throws {
        XCTAssertEqual(RekorderCommand.run(["list", "--json", "--dir", folder.path]).output, "[\n\n]")

        try makeFile("A.m4a", created: 1_000)
        try makeFile("B.m4a", created: 2_000)
        try makeFile("C.m4a", created: 3_000)

        let result = RekorderCommand.run(["list", "--limit", "2", "--json", "--dir", folder.path])
        XCTAssertEqual(try decode([Recording].self, from: result.output).map(\.name), ["C", "B"])
    }

    func testPlainListShowsNamesAndPaths() throws {
        let file = try makeFile("Planning.m4a", created: 1_000)

        let result = RekorderCommand.run(["list", "--dir", folder.path])

        XCTAssertEqual(result.exitCode, 0)
        XCTAssertTrue(result.output.contains("Planning"))
        XCTAssertTrue(result.output.contains(file.lastPathComponent))
    }

    func testUsageErrors() {
        XCTAssertEqual(RekorderCommand.run(["frobnicate"]).exitCode, 2)
        XCTAssertEqual(RekorderCommand.run(["list", "--limit", "zero"]).exitCode, 2)
        XCTAssertEqual(RekorderCommand.run(["list", "extra"]).exitCode, 2)
        XCTAssertEqual(RekorderCommand.run(["last", "--dir"]).exitCode, 2)
        XCTAssertEqual(RekorderCommand.run(["--dir", "status"]).exitCode, 2)
        XCTAssertEqual(RekorderCommand.run(["--dir", "--json", "list"]).exitCode, 2)
        XCTAssertEqual(RekorderCommand.run(["list", "--dir", "--json"]).exitCode, 2)
        XCTAssertEqual(RekorderCommand.run(["--json"]).exitCode, 2)
    }

    func testHelpAndNoArgumentsPrintUsage() {
        XCTAssertEqual(RekorderCommand.run([]), RekorderCommandResult(output: RekorderCommand.usage, errorOutput: "", exitCode: 0))
        XCTAssertEqual(RekorderCommand.run(["help"]).output, RekorderCommand.usage)
    }

    func testDurationFormatting() {
        XCTAssertEqual(RekorderCommand.formatDuration(24.4), "00:24")
        XCTAssertEqual(RekorderCommand.formatDuration(3_725), "1:02:05")
    }
}
