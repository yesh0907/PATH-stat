import XCTest

/// Layout stability & compact spacing: switching direction, moving from trains to singleTrain,
/// failed refreshes, noTrains, and in-app loading → trains must not shift the direction control
/// or train cards, and no dead space / off-screen height may appear.
final class LayoutUITests: PATHStatUITestCase {
    @MainActor
    func testSwitchingDirectionDoesNotShiftLayout() throws {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-33S").isSelected)
        XCTAssertFalse(element(app, "favorites-section").exists)
        XCTAssertFalse(element(app, "later-trains").exists)

        let tracked = [
            "direction-control", "destination-23S", "destination-33S", "more-destinations",
            "next-train", "following-train",
        ]

        let on33rd = try frames(app, tracked)
        assertOnScreen(app, try XCTUnwrap(on33rd["next-train"]), "next-train on 33rd St")
        attachScreenshot(app, "direction-33S")

        // Switch to Work (23rd St) quick pick.
        element(app, "destination-23S").tap()
        wait(for: element(app, "destination-23S"), "isSelected == true")
        let onWork = try frames(app, tracked)
        try assertFramesEqual(on33rd, onWork, tracked: tracked, label: "switching to Work")
        assertOnScreen(app, try XCTUnwrap(onWork["next-train"]), "next-train on Work")

        // Switch to WTC via More menu.
        element(app, "more-destinations").tap()
        let wtc = element(app, "menu-destination-WTC")
        XCTAssertTrue(wtc.waitForExistence(timeout: timeout))
        wtc.tap()
        wait(for: element(app, "more-destinations"), "label CONTAINS 'selected WTC'")
        let onWTC = try frames(app, tracked)
        try assertFramesEqual(on33rd, onWTC, tracked: tracked, label: "switching to WTC via More")
        assertOnScreen(app, try XCTUnwrap(onWTC["next-train"]), "next-train on WTC")
        XCTAssertTrue(element(app, "next-train").label.contains("World Trade Center"))
        attachScreenshot(app, "direction-WTC")

        // Switch back to 33rd St.
        element(app, "destination-33S").tap()
        wait(for: element(app, "destination-33S"), "isSelected == true")
        let backOn33rd = try frames(app, tracked)
        try assertFramesEqual(onWTC, backOn33rd, tracked: tracked, label: "switching back to 33rd St")
    }

    @MainActor
    func testSwitchingDirectionWithLiveActivityDoesNotShiftLayout() throws {
        let app = launch(scenario: "trains", location: "40.7432,-73.9925")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-GRV").isSelected)
        XCTAssertTrue(element(app, "destination-33S").exists)

        let follow = element(app, "live-activity-button")
        XCTAssertTrue(follow.waitForExistence(timeout: timeout))
        scroll(app, until: follow, direction: .up)
        follow.tap()
        XCTAssertTrue(element(app, "live-activity-status").waitForExistence(timeout: timeout))

        let tracked = [
            "direction-control", "destination-GRV", "destination-33S", "more-destinations",
            "next-train", "following-train", "live-activity-status",
        ]
        let onGrove = try frames(app, tracked)

        element(app, "destination-33S").tap()
        wait(for: element(app, "destination-33S"), "isSelected == true")
        let switchButton = element(app, "live-activity-button")
        let stopButton = element(app, "live-activity-stop")
        XCTAssertTrue(switchButton.waitForExistence(timeout: timeout))
        XCTAssertTrue(stopButton.exists)
        XCTAssertEqual(switchButton.frame.midY, stopButton.frame.midY, accuracy: 1, "Switch and Stop are not on one row")
        let on33rd = try frames(app, tracked)
        // The status text changes here, so its width does too; its position and height don't.
        let layoutTracked = tracked.filter { $0 != "live-activity-status" }
        try assertFramesEqual(onGrove, on33rd, tracked: layoutTracked, label: "switching direction with a Live Activity for another trip")
        let statusBefore = try XCTUnwrap(onGrove["live-activity-status"])
        let statusAfter = try XCTUnwrap(on33rd["live-activity-status"])
        XCTAssertEqual(statusBefore.minX, statusAfter.minX, accuracy: 0.5, "live-activity-status x moved")
        XCTAssertEqual(statusBefore.minY, statusAfter.minY, accuracy: 0.5, "live-activity-status y moved")
        XCTAssertEqual(statusBefore.height, statusAfter.height, accuracy: 0.5, "live-activity-status height changed")
        attachScreenshot(app, "live-activity-other-trip")

        element(app, "destination-GRV").tap()
        wait(for: element(app, "destination-GRV"), "isSelected == true")
        let backOnGrove = try frames(app, tracked)
        try assertFramesEqual(onGrove, backOnGrove, tracked: tracked, label: "switching back with a Live Activity")
    }

    @MainActor
    func testSingleTrainMatchesTrainsLayoutAndHasNoDeadSpace() throws {
        let sharedTracked = ["direction-control", "next-train"]

        let trainsApp = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(trainsApp, "next-train").waitForExistence(timeout: timeout))
        let trainsFrames = try frames(trainsApp, sharedTracked + ["following-train"])
        let trainsFollowing = try XCTUnwrap(trainsFrames["following-train"])
        trainsApp.terminate()

        let app = launch(scenario: "singleTrain", location: "40.7190,-74.0430")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-33S").isSelected)
        let on33rd = try frames(app, sharedTracked + ["following-train"])
        try assertFramesEqual(trainsFrames, on33rd, tracked: sharedTracked + ["following-train"], label: "trains vs singleTrain (33rd St)")

        // Pick WTC via More menu — Grove St → WTC is only Newark–WTC (1 train in singleTrain).
        element(app, "more-destinations").tap()
        let wtc = element(app, "menu-destination-WTC")
        XCTAssertTrue(wtc.waitForExistence(timeout: timeout))
        wtc.tap()
        wait(for: element(app, "more-destinations"), "label CONTAINS 'selected WTC'")

        XCTAssertTrue(element(app, "next-train").exists)
        let placeholder = element(app, "following-train-placeholder")
        XCTAssertTrue(placeholder.waitForExistence(timeout: timeout))
        XCTAssertFalse(element(app, "later-trains").exists)
        XCTAssertFalse(element(app, "later-trains-placeholder").exists)
        XCTAssertFalse(element(app, "following-train").exists)
        XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'later-train-'")).count, 0)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "following-train").count, 0)

        let onWTC = try frames(app, sharedTracked)
        try assertFramesEqual(trainsFrames, onWTC, tracked: sharedTracked, label: "trains vs singleTrain (WTC)")
        let placeholderFrame = placeholder.frame
        assertOnScreen(app, placeholderFrame, "following-train-placeholder")
        XCTAssertEqual(placeholderFrame.minY, trainsFollowing.minY, accuracy: 0.5, "following placeholder y differs from following card")
        XCTAssertEqual(placeholderFrame.height, trainsFollowing.height, accuracy: 0.5, "following placeholder height differs from following card")
        attachScreenshot(app, "single-train")
    }

    @MainActor
    func testLoadingToTrainsDoesNotShiftLayout() throws {
        // Single live app run: measure loading cards, trigger deterministic in-app load completion,
        // and verify direction control plus both train card slots hold identical frames.
        let app = launch(scenario: "loadingThenTrains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(app, "state-loading").waitForExistence(timeout: timeout))
        let loadingControl = element(app, "direction-control").frame
        let loadingNext = element(app, "loading-next-train").frame
        let loadingFollowing = element(app, "loading-following-train").frame
        XCTAssertFalse(loadingControl.isEmpty)
        XCTAssertFalse(loadingNext.isEmpty)
        XCTAssertFalse(loadingFollowing.isEmpty)
        attachScreenshot(app, "loading-layout")

        let completeLoad = element(app, "debug-complete-load")
        XCTAssertTrue(completeLoad.waitForExistence(timeout: timeout))
        completeLoad.tap()

        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "following-train").waitForExistence(timeout: timeout))
        let loadedControl = element(app, "direction-control").frame
        let loadedNext = element(app, "next-train").frame
        let loadedFollowing = element(app, "following-train").frame

        assertFrameEqual(loadingControl, loadedControl, label: "direction-control on loading → trains")
        assertFrameEqual(loadingNext, loadedNext, label: "next-train slot on loading → trains")
        assertFrameEqual(loadingFollowing, loadedFollowing, label: "following-train slot on loading → trains")
        attachScreenshot(app, "loaded-after-transition")
    }

    @MainActor
    func testOfflineWithDataAndNoTrainsDoNotShiftLayout() throws {
        let tracked = ["direction-control", "next-train", "following-train"]

        let trainsApp = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(trainsApp, "next-train").waitForExistence(timeout: timeout))
        let trainsFrames = try frames(trainsApp, tracked)
        let trainsBoardMinY = element(trainsApp, "train-board").frame.minY
        trainsApp.terminate()

        // Failed refresh notice stays in-place under the trip title: cards do not move.
        let offlineApp = launch(scenario: "offlineWithData", location: "40.7190,-74.0430")
        XCTAssertTrue(element(offlineApp, "offline-banner").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(offlineApp, "next-train").exists)
        let offlineFrames = try frames(offlineApp, tracked)
        try assertFramesEqual(trainsFrames, offlineFrames, tracked: tracked, label: "trains vs offlineWithData")
        offlineApp.terminate()

        // Empty-feed state keeps direction control and top of the board stationary.
        let noTrainsApp = launch(scenario: "noTrains", location: "40.7190,-74.0430")
        let empty = element(noTrainsApp, "state-no-trains")
        XCTAssertTrue(empty.waitForExistence(timeout: timeout))
        let noTrainsControl = element(noTrainsApp, "direction-control").frame
        assertFrameEqual(try XCTUnwrap(trainsFrames["direction-control"]), noTrainsControl, label: "direction-control on trains vs noTrains")
        XCTAssertEqual(empty.frame.minY, trainsBoardMinY, accuracy: 0.5, "board top shifted in noTrains")
    }

    // MARK: Helpers

    @MainActor
    private func assertOnScreen(_ app: XCUIApplication, _ frame: CGRect, _ name: String) {
        XCTAssertFalse(frame.isEmpty, "\(name) frame is empty")
        XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(name) is off-screen left (\(frame))")
        XCTAssertLessThanOrEqual(frame.maxX, app.frame.width + 1, "\(name) is off-screen right (\(frame) vs width \(app.frame.width))")
    }

    /// One accessibility lookup per element: `.frame` fails the test if nothing matches, and an
    /// empty frame means the element is not laid out.
    @MainActor
    private func frames(_ app: XCUIApplication, _ tracked: [String]) throws -> [String: CGRect] {
        var result: [String: CGRect] = [:]
        for id in tracked {
            let frame = element(app, id).frame
            XCTAssertFalse(frame.isEmpty, id)
            result[id] = frame
        }
        return result
    }

    @MainActor
    private func assertFramesEqual(_ a: [String: CGRect], _ b: [String: CGRect], tracked: [String], label: String) throws {
        for id in tracked {
            assertFrameEqual(try XCTUnwrap(a[id], id), try XCTUnwrap(b[id], id), label: "\(id) when \(label)")
        }
    }

    @MainActor
    private func assertFrameEqual(_ first: CGRect, _ second: CGRect, label: String) {
        XCTAssertEqual(first.minX, second.minX, accuracy: 0.5, "\(label): x moved")
        XCTAssertEqual(first.minY, second.minY, accuracy: 0.5, "\(label): y moved")
        XCTAssertEqual(first.width, second.width, accuracy: 0.5, "\(label): width changed")
        XCTAssertEqual(first.height, second.height, accuracy: 0.5, "\(label): height changed")
    }
}
