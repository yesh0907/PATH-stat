import XCTest

/// Renders the shared Live Activity views via `-LiveActivityGallery <state>` (fixed sample
/// data, no ActivityKit, no network) and attaches one screenshot per state:
/// `live-activity-gallery-<state>`.
final class LiveActivityGalleryUITests: XCTestCase {
    private let timeout: TimeInterval = 10

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor func testLive() { check("live", expecting: "Updated") }
    @MainActor func testLiveFollowingRowIsStaticMinuteReadout() {
        let app = XCUIApplication()
        app.launchArguments = ["-LiveActivityGallery", "live"]
        app.launch()
        let lockScreen = element(app, "live-activity-lockscreen")
        XCTAssertTrue(lockScreen.waitForExistence(timeout: timeout))
        let following = lockScreen.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Then:")).firstMatch
        XCTAssertTrue(following.waitForExistence(timeout: timeout), "Lock Screen should show a following-train row")
        XCTAssertTrue(following.label.contains("in about"), following.label)
        XCTAssertTrue(following.label.contains("minute"), following.label)
    }
    @MainActor func testRolledOver() { check("rolledOver", expecting: "Updated") }
    @MainActor func testStale() { check("stale", expecting: "Updated") }
    @MainActor func testOffline() { check("offline", expecting: "Can't update") }
    @MainActor func testScheduledFollowingIsMarkedScheduled() {
        check("scheduledFollowing", expecting: "Updated")
        assertScheduledRow("scheduledFollowing", prefix: "Then:")
    }
    @MainActor func testScheduledOnlyIsMarkedScheduled() {
        check("scheduledOnly", expecting: "Scheduled train to World Trade Center")
        assertScheduledRow("scheduledOnly", prefix: "Next:")
    }
    @MainActor func testEnded() { check("ended", expecting: "Live Activity ended") }

    @MainActor
    private func assertScheduledRow(_ state: String, prefix: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-LiveActivityGallery", state]
        app.launch()
        let lockScreen = element(app, "live-activity-lockscreen")
        XCTAssertTrue(lockScreen.waitForExistence(timeout: timeout))
        let row = lockScreen.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", prefix, "Scheduled train to World Trade Center")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: timeout), "Lock Screen \(prefix) row should be marked scheduled for \(state)")
        XCTAssertTrue(row.label.contains("no real-time status"), row.label)
    }

    @MainActor
    private func check(_ state: String, expecting text: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-LiveActivityGallery", state]
        app.launch()
        XCTAssertTrue(element(app, "live-activity-gallery").waitForExistence(timeout: timeout))
        for part in ["lockscreen", "compact", "minimal", "expanded"] {
            XCTAssertTrue(element(app, "live-activity-\(part)").exists, "missing \(part)")
        }
        let lockScreen = element(app, "live-activity-lockscreen")
        let match = lockScreen.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        let matchesSelf = lockScreen.label.contains(text)
        XCTAssertTrue(matchesSelf || match.waitForExistence(timeout: timeout), "Lock Screen should show “\(text)” for \(state)")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "live-activity-gallery-\(state)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }
}
