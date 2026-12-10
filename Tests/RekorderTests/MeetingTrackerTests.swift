import XCTest
@testable import Rekorder

final class MeetingTrackerTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    private func at(_ seconds: TimeInterval) -> Date {
        start.addingTimeInterval(seconds)
    }

    func testMeetingIsDetectedOnlyAfterStartDelay() {
        var tracker = MeetingTracker()

        tracker.update(appsOnMic: ["Slack"], now: at(0))
        XCTAssertNil(tracker.activeMeeting)
        tracker.update(appsOnMic: ["Slack"], now: at(2))
        XCTAssertNil(tracker.activeMeeting)
        tracker.update(appsOnMic: ["Slack"], now: at(3))
        XCTAssertEqual(tracker.activeMeeting, DetectedMeeting(appName: "Slack"))
    }

    func testBriefMicUseIsIgnored() {
        var tracker = MeetingTracker()

        tracker.update(appsOnMic: ["Slack"], now: at(0))
        tracker.update(appsOnMic: ["Slack"], now: at(1))
        tracker.update(appsOnMic: [], now: at(2))
        tracker.update(appsOnMic: [], now: at(10))
        XCTAssertNil(tracker.activeMeeting)
    }

    func testInterruptedMicUseRestartsTheDelay() {
        var tracker = MeetingTracker()

        tracker.update(appsOnMic: ["Slack"], now: at(0))
        tracker.update(appsOnMic: ["Slack"], now: at(2))
        tracker.update(appsOnMic: [], now: at(2.5))
        tracker.update(appsOnMic: ["Slack"], now: at(3))
        XCTAssertNil(tracker.activeMeeting)
        tracker.update(appsOnMic: ["Slack"], now: at(6))
        XCTAssertEqual(tracker.activeMeeting?.appName, "Slack")
    }

    func testMeetingSurvivesAShortGapButEndsAfterGracePeriod() {
        var tracker = MeetingTracker()
        tracker.update(appsOnMic: ["Slack"], now: at(0))
        tracker.update(appsOnMic: ["Slack"], now: at(3))
        tracker.update(appsOnMic: ["Slack"], now: at(10))

        tracker.update(appsOnMic: [], now: at(11))
        tracker.update(appsOnMic: [], now: at(14))
        XCTAssertEqual(tracker.activeMeeting?.appName, "Slack")

        tracker.update(appsOnMic: ["Slack"], now: at(14.5))
        tracker.update(appsOnMic: [], now: at(15))
        tracker.update(appsOnMic: [], now: at(19))
        XCTAssertEqual(tracker.activeMeeting?.appName, "Slack")

        tracker.update(appsOnMic: [], now: at(19.5))
        XCTAssertNil(tracker.activeMeeting)
    }

    func testEndedMeetingIsDetectedAgainAsANewMeeting() {
        var tracker = MeetingTracker()
        tracker.update(appsOnMic: ["Slack"], now: at(0))
        tracker.update(appsOnMic: ["Slack"], now: at(3))
        tracker.update(appsOnMic: [], now: at(4))
        tracker.update(appsOnMic: [], now: at(9))
        XCTAssertNil(tracker.activeMeeting)

        tracker.update(appsOnMic: ["Slack"], now: at(20))
        XCTAssertNil(tracker.activeMeeting)
        tracker.update(appsOnMic: ["Slack"], now: at(23))
        XCTAssertEqual(tracker.activeMeeting?.appName, "Slack")
    }

    func testSecondAppDoesNotReplaceTheActiveMeeting() {
        var tracker = MeetingTracker()
        tracker.update(appsOnMic: ["Slack"], now: at(0))
        tracker.update(appsOnMic: ["Slack"], now: at(3))

        tracker.update(appsOnMic: ["Slack", "Zoom"], now: at(4))
        tracker.update(appsOnMic: ["Slack", "Zoom"], now: at(30))
        XCTAssertEqual(tracker.activeMeeting?.appName, "Slack")
    }

    func testOtherAppTakesOverOnceTheFirstMeetingEnds() {
        var tracker = MeetingTracker()
        tracker.update(appsOnMic: ["Slack"], now: at(0))
        tracker.update(appsOnMic: ["Slack"], now: at(3))
        tracker.update(appsOnMic: ["Slack", "Zoom"], now: at(4))
        tracker.update(appsOnMic: ["Slack", "Zoom"], now: at(9))

        tracker.update(appsOnMic: ["Zoom"], now: at(10))
        XCTAssertEqual(tracker.activeMeeting?.appName, "Slack")
        tracker.update(appsOnMic: ["Zoom"], now: at(14))
        XCTAssertEqual(tracker.activeMeeting?.appName, "Zoom")
    }

    func testAppsStartingTogetherResolveDeterministically() {
        var tracker = MeetingTracker()
        tracker.update(appsOnMic: ["Zoom", "Slack"], now: at(0))
        tracker.update(appsOnMic: ["Zoom", "Slack"], now: at(3))
        XCTAssertEqual(tracker.activeMeeting?.appName, "Slack")
    }
}
