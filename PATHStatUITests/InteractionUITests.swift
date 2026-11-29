import XCTest

/// Station picker, favorites and Live Activity interactions in scenario mode.
final class InteractionUITests: PATHStatUITestCase {
    @MainActor
    func testStationPickerChangesOrigin() {
        let app = launch(scenario: "trains")
        let header = element(app, "station-header")
        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        header.tap()
        let hoboken = element(app, "station-HOB")
        XCTAssertTrue(hoboken.waitForExistence(timeout: timeout))
        attachScreenshot(app, "station-picker")
        hoboken.tap()
        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        let predicate = NSPredicate(format: "label CONTAINS 'Hoboken'")
        expectation(for: predicate, evaluatedWith: header)
        waitForExpectations(timeout: timeout)
        // 33rd St is still reachable from Hoboken (Hoboken–33rd St), so the destination is kept.
        XCTAssertTrue(element(app, "destination-33S").isSelected)
    }

    @MainActor
    func testDirectionControlSwipesBetweenQuickPicks() {
        // At Grove St the quick picks read 33rd St (left) then WTC (right).
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let control = element(app, "direction-control")
        XCTAssertTrue(control.waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-33S").isSelected)

        control.swipeLeft()
        wait(for: element(app, "destination-WTC"), "isSelected == true")
        XCTAssertFalse(element(app, "destination-33S").isSelected)

        // Already at the rightmost quick pick: another left swipe changes nothing.
        control.swipeLeft()
        XCTAssertTrue(element(app, "destination-WTC").isSelected)

        control.swipeRight()
        wait(for: element(app, "destination-33S"), "isSelected == true")

        // Taps still work.
        element(app, "destination-WTC").tap()
        wait(for: element(app, "destination-WTC"), "isSelected == true")
        XCTAssertTrue(element(app, "more-destinations").exists)
    }

    @MainActor
    func testDirectionControlSwipesBackIntoMoreSelection() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let control = element(app, "direction-control")
        let more = element(app, "more-destinations")
        XCTAssertTrue(control.waitForExistence(timeout: timeout))
        XCTAssertTrue(more.exists)

        more.tap()
        let hoboken = element(app, "menu-destination-HOB")
        XCTAssertTrue(hoboken.waitForExistence(timeout: timeout))
        hoboken.tap()
        wait(for: more, "label CONTAINS 'selected Hoboken'")

        control.swipeRight()
        wait(for: element(app, "destination-WTC"), "isSelected == true")

        control.swipeLeft()
        wait(for: more, "label CONTAINS 'selected Hoboken'")
        XCTAssertFalse(element(app, "destination-WTC").isSelected)
    }

    @MainActor
    func testFavoriteSwitchesTrip() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let header = element(app, "station-header")
        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-33S").isSelected)

        let favorite = element(app, "favorite-GRV-WTC")
        XCTAssertTrue(favorite.waitForExistence(timeout: timeout))
        scroll(app, until: favorite, direction: .up)
        favorite.tap()
        wait(for: element(app, "destination-WTC"), "isSelected == true")
        XCTAssertFalse(element(app, "destination-33S").isSelected)
        XCTAssertTrue(favorite.isSelected)
        attachScreenshot(app, "favorite-switch")

        scroll(app, until: header, direction: .down)
        header.tap()
        let hoboken = element(app, "station-HOB")
        XCTAssertTrue(hoboken.waitForExistence(timeout: timeout))
        scroll(app, until: hoboken, direction: .up)
        hoboken.tap()
        wait(for: header, "label CONTAINS 'Hoboken'")
    }

    // MARK: Station presets

    @MainActor
    func testWorkPresetUsesCurrentStationAsOrigin() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let work = element(app, "station-preset-work")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        scroll(app, until: work, direction: .up)
        XCTAssertFalse(work.label.contains("no direct service"), work.label)
        attachScreenshot(app, "station-presets")
        work.tap()
        scroll(app, until: element(app, "more-destinations"), direction: .down)
        wait(for: element(app, "more-destinations"), "label CONTAINS 'selected 23rd'")
        XCTAssertTrue(element(app, "station-header").label.contains("Grove Street"))
        XCTAssertTrue(element(app, "favorite-GRV-33S").exists, "route favorites are kept")
    }

    @MainActor
    func testPresetWithoutDirectServiceShowsMessageAndKeepsTrip() {
        let app = launch(scenario: "trains")
        let header = element(app, "station-header")
        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        header.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: timeout))
        search.tap()
        search.typeText("Newark")
        let newark = element(app, "station-NWK")
        XCTAssertTrue(newark.waitForExistence(timeout: timeout))
        newark.tap()
        wait(for: header, "label CONTAINS 'Newark'")

        let work = element(app, "station-preset-work")
        scroll(app, until: work, direction: .up)
        XCTAssertTrue(work.label.contains("no direct service"), work.label)
        work.tap()
        let message = element(app, "station-preset-message")
        XCTAssertTrue(message.waitForExistence(timeout: timeout))
        XCTAssertEqual(message.label, "No direct service from Newark to 23rd St")
        attachScreenshot(app, "station-preset-unavailable")
        scroll(app, until: header, direction: .down)
        XCTAssertTrue(header.label.contains("Newark"))
    }

    @MainActor
    func testSaveAndRemoveStationPreset() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        element(app, "destination-WTC").tap()
        wait(for: element(app, "destination-WTC"), "isSelected == true")

        let add = element(app, "station-preset-add")
        scroll(app, until: add, direction: .up)
        add.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.typeText("Gym")
        app.alerts.buttons["Save"].tap()

        let gym = element(app, "station-preset-gym")
        XCTAssertTrue(gym.waitForExistence(timeout: timeout))
        XCTAssertTrue(gym.label.hasPrefix("Gym"), gym.label)
        attachScreenshot(app, "station-preset-saved")

        gym.press(forDuration: 1.5)
        app.buttons["Remove Preset"].tap()
        wait(for: gym, "exists == false")
        XCTAssertTrue(element(app, "station-preset-work").exists)
    }

    // MARK: Live Activity (in-memory stub backend in scenario mode)

    @MainActor
    func testStartAndStopLiveActivity() {
        let app = launch(scenario: "trains")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        let button = element(app, "live-activity-button")
        XCTAssertTrue(button.waitForExistence(timeout: timeout))
        scroll(app, until: button, direction: .up)
        button.tap()

        let status = element(app, "live-activity-status")
        XCTAssertTrue(status.waitForExistence(timeout: timeout))
        XCTAssertTrue(status.label.contains("On Lock Screen"), status.label)
        XCTAssertFalse(element(app, "live-activity-button").exists)
        let stop = element(app, "live-activity-stop")
        XCTAssertTrue(stop.exists)
        scroll(app, until: stop, direction: .up)
        attachScreenshot(app, "live-activity-started")

        stop.tap()
        wait(for: status, "exists == false")
        XCTAssertTrue(element(app, "live-activity-button").waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "live-activity-stop").exists)
        attachScreenshot(app, "live-activity-stopped")
    }
}
