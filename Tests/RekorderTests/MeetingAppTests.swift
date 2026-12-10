import XCTest
@testable import Rekorder

final class MeetingAppTests: XCTestCase {
    func testHelperProcessesMatchTheirApp() {
        let apps = MeetingApp.defaults
        XCTAssertEqual(apps.name(forBundleID: "com.tinyspeck.slackmacgap.helper"), "Slack")
        XCTAssertEqual(apps.name(forBundleID: "com.google.Chrome.helper"), "Google Chrome")
        XCTAssertEqual(apps.name(forBundleID: "com.microsoft.teams2.modulehost"), "Microsoft Teams")
        XCTAssertEqual(apps.name(forBundleID: "Cisco-Systems.Spark"), "Webex")
    }

    func testUnknownAndEmptyBundleIDsDoNotMatch() {
        let apps = MeetingApp.defaults
        XCTAssertNil(apps.name(forBundleID: "com.apple.Terminal"))
        XCTAssertNil(apps.name(forBundleID: ""))
    }

    func testEntryWithEmptyPrefixMatchesNothing() {
        let apps = [MeetingApp(bundleIDPrefix: "", name: "Everything")]
        XCTAssertNil(apps.name(forBundleID: "com.apple.Terminal"))
    }

    func testListSurvivesEncoding() throws {
        let data = try JSONEncoder().encode(MeetingApp.defaults)
        XCTAssertEqual(try JSONDecoder().decode([MeetingApp].self, from: data), MeetingApp.defaults)
    }
}
