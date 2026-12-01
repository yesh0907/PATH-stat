import XCTest

/// Drives the app in its deterministic `-UITestScenario` modes (stub feed, fixed location,
/// throwaway favourites) and attaches a screenshot per test. Interaction and layout tests live
/// in `InteractionUITests` / `LayoutUITests` (same base class) so parallel testing can balance them.
final class PATHStatUITests: PATHStatUITestCase {
    // MARK: Scenarios

    @MainActor
    func testLoading() {
        let app = launch(scenario: "loading")
        XCTAssertTrue(element(app, "state-loading").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "loading-next-train").exists)
        XCTAssertTrue(element(app, "loading-following-train").exists)
        XCTAssertFalse(element(app, "next-train").exists)
        attachScreenshot(app, "loading")
    }

    @MainActor
    func testTrains() {
        let app = launch(scenario: "trains")
        let next = element(app, "next-train")
        XCTAssertTrue(next.waitForExistence(timeout: timeout))
        assertOnScreen(app, next, "next-train")
        // The card names the train's line terminus; Grove St → 23rd St rides the Journal Square–33rd St line.
        XCTAssertTrue(next.label.hasPrefix("Next train to 33rd Street"), next.label)
        XCTAssertTrue(next.label.contains(" line, arriving "), next.label)
        XCTAssertTrue(element(app, "following-train").exists)
        XCTAssertFalse(element(app, "later-trains").exists)
        XCTAssertFalse(element(app, "favorites-section").exists)
        XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'later-train-'")).count, 0)
        XCTAssertTrue(element(app, "freshness-footer").label.hasPrefix("Updated"))
        XCTAssertTrue(element(app, "station-header").label.contains("Grove Street"))
        // At Grove St with default favorites (Home, Work): quick picks are Work (23S) + 33rd St (33S),
        // with Work (the first quick pick) selected by the smart rule.
        XCTAssertTrue(element(app, "destination-23S").isSelected)
        XCTAssertTrue(element(app, "destination-33S").exists)
        XCTAssertFalse(element(app, "destination-33S").isSelected)
        let liveActivity = element(app, "live-activity-button")
        XCTAssertTrue(liveActivity.exists)
        XCTAssertTrue(liveActivity.isEnabled)
        XCTAssertFalse(element(app, "live-activity-status").exists)
        attachScreenshot(app, "trains")
    }

    @MainActor
    func testNoTrains() {
        let app = launch(scenario: "noTrains")
        let empty = element(app, "state-no-trains")
        XCTAssertTrue(empty.waitForExistence(timeout: timeout))
        assertOnScreen(app, empty, "state-no-trains")
        XCTAssertTrue(empty.label.contains("No trains to 23rd St right now"), empty.label)
        XCTAssertTrue(element(app, "freshness-footer").label.hasPrefix("Updated"))
        XCTAssertFalse(element(app, "next-train").exists)
        XCTAssertFalse(element(app, "next-train-scheduled").exists)
        attachScreenshot(app, "no-trains")
    }

    @MainActor
    func testScheduleFallbackShowsTwoScheduledTrainsWithUnknownRealtimeStatus() {
        // Empty realtime board + two timetable departures: Next and Following cards, like the
        // Live Activity, both marked scheduled.
        let app = launch(scenario: "scheduleFallback")
        let scheduled = element(app, "next-train-scheduled")
        XCTAssertTrue(scheduled.waitForExistence(timeout: timeout))
        assertOnScreen(app, scheduled, "next-train-scheduled")
        XCTAssertTrue(scheduled.label.hasPrefix("Next train, scheduled to World Trade Center"), scheduled.label)
        XCTAssertTrue(scheduled.label.contains("departing"), scheduled.label)
        XCTAssertTrue(scheduled.label.hasSuffix("No real-time status reported."), scheduled.label)
        let following = element(app, "following-train-scheduled")
        XCTAssertTrue(following.exists)
        assertOnScreen(app, following, "following-train-scheduled")
        XCTAssertTrue(following.label.hasPrefix("Following train, scheduled to World Trade Center"), following.label)
        XCTAssertTrue(following.label.hasSuffix("No real-time status reported."), following.label)
        XCTAssertTrue(app.staticTexts["Next · Scheduled"].exists || app.staticTexts["NEXT · SCHEDULED"].exists)
        XCTAssertTrue(element(app, "freshness-footer").label.hasPrefix("Real-time feed updated"))
        XCTAssertTrue(element(app, "more-destinations").label.contains("selected WTC"))
        XCTAssertFalse(element(app, "next-train").exists)
        XCTAssertFalse(element(app, "following-train").exists)
        XCTAssertFalse(element(app, "following-train-placeholder").exists)
        XCTAssertFalse(element(app, "state-no-trains").exists)
        // As with the Live Activity, timetable trains can be tracked.
        XCTAssertTrue(element(app, "live-activity-button").exists)
        attachScreenshot(app, "schedule-fallback")
    }

    @MainActor
    func testSingleTrainShowsScheduledFollowingTrain() {
        let app = launch(scenario: "singleTrainScheduled")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        let following = element(app, "following-train-scheduled")
        XCTAssertTrue(following.waitForExistence(timeout: timeout))
        assertOnScreen(app, following, "following-train-scheduled")
        XCTAssertTrue(following.label.hasPrefix("Following train, scheduled to World Trade Center"), following.label)
        XCTAssertTrue(following.label.contains("departing"), following.label)
        XCTAssertTrue(app.staticTexts["Following · Scheduled"].exists || app.staticTexts["FOLLOWING · SCHEDULED"].exists)
        XCTAssertFalse(element(app, "following-train").exists)
        XCTAssertFalse(element(app, "following-train-placeholder").exists)
        // The Live Activity strip stays on the realtime next train.
        XCTAssertTrue(element(app, "live-activity-button").exists)
        attachScreenshot(app, "single-train-scheduled-following")
    }

    @MainActor
    func testSingleTrainWithoutTimetableKeepsPlaceholder() {
        let app = launch(scenario: "singleTrain")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "following-train-scheduled").exists)
    }

    @MainActor
    func testOffline() {
        let app = launch(scenario: "offline")
        XCTAssertTrue(element(app, "state-offline").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["Can't reach PATH"].exists)
        XCTAssertTrue(element(app, "retry-button").exists)
        attachScreenshot(app, "offline")
    }

    @MainActor
    func testLocationDenied() {
        let app = launch(scenario: "locationDenied")
        let banner = element(app, "location-denied-banner")
        XCTAssertTrue(banner.waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["Location is off — showing Grove St"].exists)
        XCTAssertTrue(element(app, "choose-station-button").exists)
        XCTAssertTrue(element(app, "open-settings-button").exists)
        let header = element(app, "station-header")
        XCTAssertTrue(header.label.contains("Grove Street"), header.label)
        XCTAssertTrue(header.label.contains("home station"), header.label)
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        attachScreenshot(app, "location-denied")
    }

    @MainActor
    func testOfflineWithDataShowsBanner() {
        let app = launch(scenario: "offlineWithData")
        let banner = element(app, "offline-banner")
        XCTAssertTrue(banner.waitForExistence(timeout: timeout))
        XCTAssertTrue(banner.label.hasPrefix("Can't update — showing data from"), banner.label)
        XCTAssertTrue(element(app, "next-train").exists)
        attachScreenshot(app, "offline-with-data")
    }

    // MARK: Smart default by location

    @MainActor
    func testNearGroveStreetDefaultsToFirstQuickPick() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let header = element(app, "station-header")
        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        XCTAssertTrue(header.label.contains("Grove Street"), header.label)
        XCTAssertTrue(header.label.contains("nearest"), header.label)
        let workChip = element(app, "destination-23S")
        XCTAssertEqual(workChip.label, "Destination 23rd St, Work")
        XCTAssertTrue(workChip.isSelected)
        let chip = element(app, "destination-33S")
        XCTAssertEqual(chip.label, "Destination 33rd St")
        XCTAssertFalse(chip.isSelected)
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        attachScreenshot(app, "near-grove-street")
    }

    @MainActor
    func testNearTwentyThirdDefaultsToGoingHome() {
        let app = launch(scenario: "trains", location: "40.7432,-73.9925")
        let header = element(app, "station-header")
        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        XCTAssertTrue(header.label.contains("23rd Street"), header.label)
        let chip = element(app, "destination-GRV")
        XCTAssertTrue(chip.exists)
        XCTAssertEqual(chip.label, "Destination Grove St, home")
        XCTAssertTrue(chip.isSelected)
        XCTAssertEqual(element(app, "trip-title").label, "Going home")
        let next = element(app, "next-train")
        XCTAssertTrue(next.waitForExistence(timeout: timeout))
        assertOnScreen(app, next, "next-train")
        XCTAssertTrue(next.label.hasPrefix("Next train to Journal Square"), next.label)
        attachScreenshot(app, "near-23rd-street")

        // Switch away from and back to home with one tap each.
        element(app, "destination-33S").tap()
        wait(for: element(app, "destination-33S"), "isSelected == true")
        XCTAssertNotEqual(element(app, "trip-title").label, "Going home")

        element(app, "destination-GRV").tap()
        wait(for: element(app, "destination-GRV"), "isSelected == true")
        XCTAssertEqual(element(app, "trip-title").label, "Going home")
        attachScreenshot(app, "one-tap-home")
    }

    @MainActor
    func testNearHobokenUsesHoboken() {
        let app = launch(scenario: "trains", location: "40.7370,-74.0300")
        let header = element(app, "station-header")
        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        XCTAssertTrue(header.label.contains("Hoboken"), header.label)
        // The smart trip heads home: Hoboken → Grove St; second quick pick is Work (23rd St).
        XCTAssertTrue(element(app, "destination-GRV").isSelected)
        XCTAssertTrue(element(app, "destination-23S").exists)
        let next = element(app, "next-train")
        XCTAssertTrue(next.waitForExistence(timeout: timeout))
        assertOnScreen(app, next, "next-train")
        attachScreenshot(app, "near-hoboken")
    }

    @MainActor
    private func assertOnScreen(_ app: XCUIApplication, _ target: XCUIElement, _ name: String) {
        let frame = target.frame
        XCTAssertFalse(frame.isEmpty, "\(name) frame is empty")
        XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(name) is off-screen left (\(frame))")
        XCTAssertLessThanOrEqual(frame.maxX, app.frame.width + 1, "\(name) is off-screen right (\(frame) vs width \(app.frame.width))")
    }
}
