import XCTest

/// Station picker, direction swipes, station favorites and Live Activity interactions in scenario mode.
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
        wait(for: header, "label CONTAINS 'Hoboken'")
        // 33rd St is still reachable from Hoboken (Hoboken–33rd St), so the destination is kept
        // while the quick picks update to Home (Grove St) and Work (23rd St).
        XCTAssertTrue(element(app, "destination-GRV").exists)
        XCTAssertTrue(element(app, "destination-23S").exists)
        wait(for: element(app, "more-destinations"), "label CONTAINS 'selected 33rd St'")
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
    func testBoardContentSwipeSwitchesDestinationWithoutShiftingLayout() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        let nextTrain = element(app, "next-train")
        let followingTrain = element(app, "following-train")
        let board = element(app, "train-board")
        XCTAssertTrue(nextTrain.waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-33S").isSelected)

        let controlBefore = element(app, "direction-control").frame
        let favoritesBefore = element(app, "favorites-section").frame
        let firstFavoriteBefore = element(app, "favorite-GRV").frame

        // Swipe left directly on the next-train card → moves to WTC.
        nextTrain.swipeLeft()
        wait(for: element(app, "destination-WTC"), "isSelected == true")
        XCTAssertTrue(nextTrain.label.contains("World Trade Center"), nextTrain.label)

        // Chrome and Favorites stay stationary after a content swipe.
        XCTAssertEqual(element(app, "direction-control").frame.minY, controlBefore.minY, accuracy: 0.5)
        XCTAssertEqual(element(app, "direction-control").frame.height, controlBefore.height, accuracy: 0.5)
        XCTAssertEqual(element(app, "favorites-section").frame.minY, favoritesBefore.minY, accuracy: 0.5)
        XCTAssertEqual(element(app, "favorite-GRV").frame.minY, firstFavoriteBefore.minY, accuracy: 0.5)
        attachScreenshot(app, "content-swipe-wtc")

        // Swipe right directly on the next-train card → moves back to 33rd St.
        nextTrain.swipeRight()
        wait(for: element(app, "destination-33S"), "isSelected == true")

        // Swipe left on the following-train card (board area) → moves to WTC.
        followingTrain.swipeLeft()
        wait(for: element(app, "destination-WTC"), "isSelected == true")

        // Swipe right on the board container → moves back to 33rd St.
        board.swipeRight()
        wait(for: element(app, "destination-33S"), "isSelected == true")

        // Vertical scroll does not switch destination.
        nextTrain.swipeUp()
        XCTAssertTrue(element(app, "destination-33S").isSelected)
        XCTAssertFalse(element(app, "destination-WTC").isSelected)
    }

    // MARK: Station favorites

    @MainActor
    func testWorkFavoriteUsesCurrentStationAsOrigin() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))

        // Home is Grove St, where the rider already is.
        let home = element(app, "favorite-GRV")
        XCTAssertTrue(home.exists)
        XCTAssertTrue(home.label.localizedCaseInsensitiveContains("you're here"), home.label)

        let work = element(app, "favorite-23S")
        XCTAssertTrue(work.exists)
        XCTAssertFalse(work.label.contains("no direct service"), work.label)
        attachScreenshot(app, "station-favorites")
        work.tap()

        wait(for: element(app, "more-destinations"), "label CONTAINS 'selected 23rd'")
        XCTAssertTrue(element(app, "station-header").label.contains("Grove Street"))
        XCTAssertTrue(work.isSelected)
    }

    @MainActor
    func testFavoriteWithoutDirectServiceShowsMessageAndKeepsTrip() {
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

        let work = element(app, "favorite-23S")
        scroll(app, until: work, direction: .up)
        XCTAssertTrue(work.label.contains("no direct service"), work.label)
        work.tap()
        let message = element(app, "favorite-message")
        XCTAssertTrue(message.waitForExistence(timeout: timeout))
        XCTAssertEqual(message.label, "No direct service from Newark to 23rd St")
        attachScreenshot(app, "favorite-unavailable")
        scroll(app, until: header, direction: .down)
        XCTAssertTrue(header.label.contains("Newark"))
    }

    @MainActor
    func testAddRenameAndRemoveFavorite() {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))

        // Add WTC via the star button next to the trip title.
        element(app, "destination-WTC").tap()
        wait(for: element(app, "destination-WTC"), "isSelected == true")
        element(app, "favorite-toggle").tap()
        let wtcFavorite = element(app, "favorite-WTC")
        XCTAssertTrue(wtcFavorite.waitForExistence(timeout: timeout))

        // Add Hoboken via the station picker's star button.
        element(app, "station-header").tap()
        let hobStar = element(app, "station-favorite-HOB")
        XCTAssertTrue(hobStar.waitForExistence(timeout: timeout))
        hobStar.tap()
        app.buttons["Cancel"].tap()
        XCTAssertTrue(element(app, "favorite-HOB").waitForExistence(timeout: timeout))

        // Rename WTC via Edit mode.
        element(app, "favorites-edit-button").tap()
        let renameWTC = element(app, "favorite-rename-WTC")
        XCTAssertTrue(renameWTC.waitForExistence(timeout: timeout))
        renameWTC.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.typeText("Downtown")
        app.alerts.buttons["Save"].tap()
        wait(for: wtcFavorite, "label CONTAINS 'Downtown'")
        attachScreenshot(app, "favorite-renamed")

        // Remove WTC and Hoboken via Edit mode.
        let removeWTC = element(app, "favorite-remove-WTC")
        XCTAssertTrue(removeWTC.waitForExistence(timeout: timeout))
        removeWTC.tap()
        wait(for: wtcFavorite, "exists == false")

        let removeHOB = element(app, "favorite-remove-HOB")
        XCTAssertTrue(removeHOB.waitForExistence(timeout: timeout))
        removeHOB.tap()
        wait(for: element(app, "favorite-HOB"), "exists == false")

        element(app, "favorites-edit-button").tap()
        XCTAssertTrue(element(app, "favorite-GRV").exists)
        XCTAssertTrue(element(app, "favorite-23S").exists)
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
