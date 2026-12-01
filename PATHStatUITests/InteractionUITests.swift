import XCTest

/// Station picker, direction swipes, More dropdown favorites (including disabled entries),
/// Edit Favorites sheet, and Live Activity interactions in scenario mode.
final class InteractionUITests: PATHStatUITestCase {
    @MainActor
    func testStationPickerChangesOriginAndShowsMatchingTrainsOnScreen() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let header = element(app, "station-header")
        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        // The Grove St default is Work; pick 33rd St so it carries over to Newport.
        element(app, "destination-33S").tap()
        wait(for: element(app, "destination-33S"), "isSelected == true")
        header.tap()

        // Change origin to Newport (33rd St stays selected as a More destination while quick picks
        // become Home and Work). Verify the visible train card is physically on-screen and matches 33rd St.
        let newport = element(app, "station-NEW")
        XCTAssertTrue(newport.waitForExistence(timeout: timeout))
        attachScreenshot(app, "station-picker")
        newport.tap()

        XCTAssertTrue(header.waitForExistence(timeout: timeout))
        wait(for: header, "label CONTAINS 'Newport'")
        XCTAssertTrue(element(app, "destination-GRV").exists)
        XCTAssertTrue(element(app, "destination-23S").exists)
        wait(for: element(app, "more-destinations"), "label CONTAINS 'selected 33rd St'")

        let next = element(app, "next-train")
        XCTAssertTrue(next.waitForExistence(timeout: timeout))
        assertOnScreen(app, next, "next-train after origin change to Newport")
        XCTAssertTrue(next.label.hasPrefix("Next train to 33rd Street"), "Expected 33rd Street trains on screen, got: \(next.label)")
        XCTAssertFalse(next.label.hasPrefix("Next train to Journal Square"), next.label)
        attachScreenshot(app, "newport-33rd-on-screen")
    }

    @MainActor
    func testDirectionControlSwipesBetweenQuickPicks() {
        // At Grove St with default favorites (Home, Work), quick picks read Work (left) then 33rd St (right),
        // starting on the first quick pick, Work.
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let control = element(app, "direction-control")
        XCTAssertTrue(control.waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-23S").isSelected)
        XCTAssertFalse(element(app, "destination-33S").isSelected)

        // Already at the leftmost quick pick: a right swipe changes nothing.
        control.swipeRight()
        XCTAssertTrue(element(app, "destination-23S").isSelected)

        control.swipeLeft()
        wait(for: element(app, "destination-33S"), "isSelected == true")
        XCTAssertFalse(element(app, "destination-23S").isSelected)

        // Already at the rightmost quick pick: another left swipe changes nothing.
        control.swipeLeft()
        XCTAssertTrue(element(app, "destination-33S").isSelected)

        control.swipeRight()
        wait(for: element(app, "destination-23S"), "isSelected == true")

        // Taps still work.
        element(app, "destination-33S").tap()
        wait(for: element(app, "destination-33S"), "isSelected == true")
        element(app, "destination-23S").tap()
        wait(for: element(app, "destination-23S"), "isSelected == true")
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
        wait(for: element(app, "destination-33S"), "isSelected == true")

        control.swipeLeft()
        wait(for: more, "label CONTAINS 'selected Hoboken'")
        XCTAssertFalse(element(app, "destination-33S").isSelected)
    }

    @MainActor
    func testBoardContentSwipeSwitchesDestinationWithoutShiftingLayout() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let nextTrain = element(app, "next-train")
        let followingTrain = element(app, "following-train")
        let board = element(app, "train-board")
        XCTAssertTrue(nextTrain.waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-23S").isSelected)

        let controlBefore = element(app, "direction-control").frame
        let nextBefore = nextTrain.frame
        let followingBefore = followingTrain.frame

        // Swipe left directly on the next-train card → moves from Work (slot 1) to 33rd St (slot 2).
        nextTrain.swipeLeft()
        wait(for: element(app, "destination-33S"), "isSelected == true")
        assertOnScreen(app, nextTrain, "next-train after swipe to 33rd St")
        assertFrameEqual(element(app, "direction-control").frame, controlBefore, label: "direction-control after swipe to 33rd St")
        assertFrameEqual(nextTrain.frame, nextBefore, label: "next-train after swipe to 33rd St")
        assertFrameEqual(followingTrain.frame, followingBefore, label: "following-train after swipe to 33rd St")

        // Swipe right directly on the next-train card → moves back to Work.
        nextTrain.swipeRight()
        wait(for: element(app, "destination-23S"), "isSelected == true")
        assertFrameEqual(element(app, "direction-control").frame, controlBefore, label: "direction-control after swipe back to Work")
        assertFrameEqual(nextTrain.frame, nextBefore, label: "next-train after swipe back to Work")
        assertFrameEqual(followingTrain.frame, followingBefore, label: "following-train after swipe back to Work")

        // Swipe left on the following-train card → moves to 33rd St.
        followingTrain.swipeLeft()
        wait(for: element(app, "destination-33S"), "isSelected == true")
        assertFrameEqual(nextTrain.frame, nextBefore, label: "next-train after following-card swipe")
        assertFrameEqual(followingTrain.frame, followingBefore, label: "following-train after following-card swipe")

        // Swipe right on the board container → moves back to Work, then return to 33rd St.
        board.swipeRight()
        wait(for: element(app, "destination-23S"), "isSelected == true")
        element(app, "destination-33S").tap()
        wait(for: element(app, "destination-33S"), "isSelected == true")

        // Select WTC via More, swipe right to 33rd St, then swipe left on content back to WTC.
        element(app, "more-destinations").tap()
        let wtc = element(app, "menu-destination-WTC")
        XCTAssertTrue(wtc.waitForExistence(timeout: timeout))
        wtc.tap()
        wait(for: element(app, "more-destinations"), "label CONTAINS 'selected WTC'")
        assertOnScreen(app, nextTrain, "next-train on WTC")
        XCTAssertTrue(nextTrain.label.contains("World Trade Center"), nextTrain.label)
        assertFrameEqual(element(app, "direction-control").frame, controlBefore, label: "direction-control on WTC")
        assertFrameEqual(nextTrain.frame, nextBefore, label: "next-train on WTC")
        assertFrameEqual(followingTrain.frame, followingBefore, label: "following-train on WTC")
        attachScreenshot(app, "content-swipe-wtc")

        nextTrain.swipeRight()
        wait(for: element(app, "destination-33S"), "isSelected == true")
        assertFrameEqual(nextTrain.frame, nextBefore, label: "next-train after swipe from WTC")
        assertFrameEqual(followingTrain.frame, followingBefore, label: "following-train after swipe from WTC")

        nextTrain.swipeLeft()
        wait(for: element(app, "more-destinations"), "label CONTAINS 'selected WTC'")
        assertOnScreen(app, nextTrain, "next-train after swipe back to WTC")
        XCTAssertTrue(nextTrain.label.contains("World Trade Center"), nextTrain.label)
        assertFrameEqual(element(app, "direction-control").frame, controlBefore, label: "direction-control after swipe back to WTC")
        assertFrameEqual(nextTrain.frame, nextBefore, label: "next-train after swipe back to WTC")
        assertFrameEqual(followingTrain.frame, followingBefore, label: "following-train after swipe back to WTC")

        // Vertical scroll does not switch destination.
        nextTrain.swipeUp()
        XCTAssertTrue(element(app, "more-destinations").label.contains("selected WTC"))
    }

    // MARK: More dropdown favorites & Edit Favorites sheet

    @MainActor
    func testMoreMenuShowsDisabledUnreachableFavorites() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let more = element(app, "more-destinations")
        XCTAssertTrue(more.waitForExistence(timeout: timeout))

        // At Grove St: Home is the current station and appears disabled with "You're here".
        more.tap()
        let homeItem = element(app, "menu-favorite-GRV")
        XCTAssertTrue(homeItem.waitForExistence(timeout: timeout))
        XCTAssertFalse(homeItem.isEnabled, "Current-station favorite should be disabled in More menu")
        attachScreenshot(app, "more-menu-grove-disabled-home")
        // Dismiss menu by tapping Work (still selected) or tapping outside.
        element(app, "menu-destination-23S").tap()
        XCTAssertTrue(element(app, "destination-23S").isSelected)

        // Switch origin to Newark: Work (23rd St) has no direct train and appears disabled.
        let header = element(app, "station-header")
        header.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: timeout))
        search.tap()
        search.typeText("Newark")
        let newark = element(app, "station-NWK")
        XCTAssertTrue(newark.waitForExistence(timeout: timeout))
        newark.tap()
        wait(for: header, "label CONTAINS 'Newark'")
        XCTAssertTrue(element(app, "destination-GRV").exists)
        XCTAssertTrue(element(app, "destination-WTC").exists)

        more.tap()
        let workItem = element(app, "menu-favorite-23S")
        XCTAssertTrue(workItem.waitForExistence(timeout: timeout))
        XCTAssertFalse(workItem.isEnabled, "Unreachable favorite should be disabled in More menu")
        attachScreenshot(app, "more-menu-newark-disabled-work")
    }

    @MainActor
    func testEditFavoritesFromMoreMenuUpdatesDirectionControl() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let more = element(app, "more-destinations")
        XCTAssertTrue(more.waitForExistence(timeout: timeout))

        // Open Edit Favorites sheet from More menu.
        more.tap()
        let editButton = element(app, "edit-favorites-button")
        XCTAssertTrue(editButton.waitForExistence(timeout: timeout))
        editButton.tap()
        XCTAssertTrue(element(app, "edit-favorites-sheet").waitForExistence(timeout: timeout))

        // Add WTC, then rename it to "Downtown".
        let addWTC = element(app, "edit-favorite-add-WTC")
        scroll(app, until: addWTC, direction: .up)
        addWTC.tap()
        let renameWTC = element(app, "edit-favorite-rename-WTC")
        XCTAssertTrue(renameWTC.waitForExistence(timeout: timeout))
        renameWTC.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.typeText("Downtown")
        app.alerts.buttons["Save"].tap()
        wait(for: element(app, "edit-favorite-WTC"), "label CONTAINS 'Downtown'")
        attachScreenshot(app, "edit-favorites-renamed")

        element(app, "edit-favorites-done").tap()
        XCTAssertTrue(element(app, "destination-WTC").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-WTC").label.contains("Downtown"))

        // Re-open Edit Favorites and remove WTC; direction control returns to Work + 33rd St.
        more.tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: timeout))
        editButton.tap()
        let removeWTC = element(app, "edit-favorite-remove-WTC")
        XCTAssertTrue(removeWTC.waitForExistence(timeout: timeout))
        removeWTC.tap()
        wait(for: element(app, "edit-favorite-WTC"), "exists == false")
        element(app, "edit-favorites-done").tap()

        XCTAssertTrue(element(app, "destination-23S").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-33S").waitForExistence(timeout: timeout))
    }

    // MARK: Live Activity (in-memory stub backend in scenario mode)

    @MainActor
    func testStartAndStopLiveActivity() {
        let app = launch(scenario: "trains")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        let button = element(app, "live-activity-button")
        XCTAssertTrue(button.waitForExistence(timeout: timeout))
        XCTAssertEqual(button.label, "Track on Lock Screen")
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

    @MainActor
    private func assertOnScreen(_ app: XCUIApplication, _ target: XCUIElement, _ name: String) {
        let frame = target.frame
        XCTAssertFalse(frame.isEmpty, "\(name) frame is empty")
        XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(name) is off-screen left (\(frame))")
        XCTAssertLessThanOrEqual(frame.maxX, app.frame.width + 1, "\(name) is off-screen right (\(frame) vs width \(app.frame.width))")
    }

    @MainActor
    private func assertFrameEqual(_ first: CGRect, _ second: CGRect, label: String) {
        XCTAssertEqual(first.minX, second.minX, accuracy: 0.5, "\(label): x moved")
        XCTAssertEqual(first.minY, second.minY, accuracy: 0.5, "\(label): y moved")
        XCTAssertEqual(first.width, second.width, accuracy: 0.5, "\(label): width changed")
        XCTAssertEqual(first.height, second.height, accuracy: 0.5, "\(label): height changed")
    }
}
