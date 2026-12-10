import XCTest
@testable import Rekorder

final class AutoStopPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 10_000)

    private func ago(_ seconds: TimeInterval) -> Date {
        now.addingTimeInterval(-seconds)
    }

    private func reason(
        silenceLimit: TimeInterval = 120,
        meetingActive: Bool,
        recordsSystemAudio: Bool = true,
        lastSound: TimeInterval,
        lastSystemSound: TimeInterval
    ) -> AutoStopReason? {
        AutoStopPolicy(silenceLimit: silenceLimit).reason(
            now: now,
            meetingActive: meetingActive,
            recordsSystemAudio: recordsSystemAudio,
            lastSoundDate: ago(lastSound),
            lastSystemSoundDate: ago(lastSystemSound)
        )
    }

    func testKeepsRecordingWhileMeetingIsActiveAndThereIsSound() {
        XCTAssertNil(reason(meetingActive: true, lastSound: 1, lastSystemSound: 1))
    }

    func testStopsWhenMeetingEndedAndSystemAudioIsQuiet() {
        XCTAssertNil(reason(meetingActive: false, lastSound: 19, lastSystemSound: 19))
        XCTAssertEqual(reason(meetingActive: false, lastSound: 20, lastSystemSound: 20), .meetingEnded)
    }

    func testMeetingEndedIgnoresMicrophoneNoiseWhenSystemAudioIsRecorded() {
        XCTAssertEqual(reason(meetingActive: false, lastSound: 0, lastSystemSound: 25), .meetingEnded)
    }

    func testMeetingEndedWaitsWhileSystemAudioKeepsPlaying() {
        XCTAssertNil(reason(meetingActive: false, lastSound: 2, lastSystemSound: 2))
    }

    func testMeetingEndedUsesMicrophoneWhenSystemAudioIsNotRecorded() {
        XCTAssertNil(reason(meetingActive: false, recordsSystemAudio: false, lastSound: 5, lastSystemSound: 500))
        XCTAssertEqual(
            reason(meetingActive: false, recordsSystemAudio: false, lastSound: 20, lastSystemSound: 500),
            .meetingEnded
        )
    }

    func testStopsAfterSilenceLimitEvenWhileMeetingIsActive() {
        XCTAssertNil(reason(silenceLimit: 30, meetingActive: true, lastSound: 29, lastSystemSound: 29))
        XCTAssertEqual(
            reason(silenceLimit: 30, meetingActive: true, lastSound: 30, lastSystemSound: 400),
            .silence(30)
        )
    }

    func testSilenceLimitOfZeroDisablesTheSilenceRule() {
        XCTAssertNil(reason(silenceLimit: 0, meetingActive: true, lastSound: 100_000, lastSystemSound: 100_000))
        XCTAssertEqual(
            reason(silenceLimit: 0, meetingActive: false, lastSound: 100_000, lastSystemSound: 100_000),
            .meetingEnded
        )
    }

    @MainActor
    func testSilenceDurationDescriptions() {
        XCTAssertEqual(AutoRecordController.describe(seconds: 30), "30 seconds")
        XCTAssertEqual(AutoRecordController.describe(seconds: 60), "1 minute")
        XCTAssertEqual(AutoRecordController.describe(seconds: 600), "10 minutes")
    }
}
