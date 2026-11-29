import XCTest

/// Layout stability & compact spacing: switching direction, moving from trains to singleTrain,
/// and loading → trains must not shift the direction control, train cards, or Favorites, and
/// there must be no dead space between the following-train card and Favorites.
final class LayoutUITests: PATHStatUITestCase {
    private let maxGapToFavorites: CGFloat = 32

    @MainActor
    func testSwitchingDirectionDoesNotShiftLayout() throws {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-33S").isSelected)
        let tracked = [
            "direction-control", "destination-33S", "destination-WTC", "more-destinations",
            "next-train", "following-train", "favorites-section", "favorite-GRV",
        ]

        let on33rd = try frames(app, tracked)
        assertCompactGap(following: try XCTUnwrap(on33rd["following-train"]), favorites: try XCTUnwrap(on33rd["favorites-section"]), label: "Grove → 33rd St")
        XCTAssertFalse(element(app, "later-trains").exists)
        attachScreenshot(app, "direction-33S")

        element(app, "destination-WTC").tap()
        wait(for: element(app, "destination-WTC"), "isSelected == true")
        let onWTC = try frames(app, tracked)
        try assertFramesEqual(on33rd, onWTC, tracked: tracked, label: "switching to WTC")
        assertCompactGap(following: try XCTUnwrap(onWTC["following-train"]), favorites: try XCTUnwrap(onWTC["favorites-section"]), label: "Grove → WTC")
        attachScreenshot(app, "direction-WTC")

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
            "next-train", "following-train", "favorites-section", "favorite-GRV", "live-activity-status",
        ]
        let onGrove = try frames(app, tracked)
        assertCompactGap(following: try XCTUnwrap(onGrove["following-train"]), favorites: try XCTUnwrap(onGrove["favorites-section"]), label: "23rd → Grove St")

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
        let sharedTracked = ["direction-control", "next-train", "favorites-section", "favorite-GRV"]

        let trainsApp = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(trainsApp, "next-train").waitForExistence(timeout: timeout))
        let trainsFrames = try frames(trainsApp, sharedTracked + ["following-train"])
        let trainsFollowing = try XCTUnwrap(trainsFrames["following-train"])
        assertCompactGap(following: trainsFollowing, favorites: try XCTUnwrap(trainsFrames["favorites-section"]), label: "trains scenario")
        trainsApp.terminate()

        let app = launch(scenario: "singleTrain", location: "40.7190,-74.0430")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(app, "destination-33S").isSelected)
        let on33rd = try frames(app, sharedTracked + ["following-train"])
        try assertFramesEqual(trainsFrames, on33rd, tracked: sharedTracked + ["following-train"], label: "trains vs singleTrain (33rd St)")

        element(app, "destination-WTC").tap()
        wait(for: element(app, "destination-WTC"), "isSelected == true")

        // Grove St → WTC is only the Newark–WTC line: exactly one train in the feed.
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
        XCTAssertEqual(placeholderFrame.minY, trainsFollowing.minY, accuracy: 0.5, "following placeholder y differs from following card")
        XCTAssertEqual(placeholderFrame.height, trainsFollowing.height, accuracy: 0.5, "following placeholder height differs from following card")
        assertCompactGap(following: placeholderFrame, favorites: try XCTUnwrap(onWTC["favorites-section"]), label: "singleTrain WTC")
        attachScreenshot(app, "single-train")
    }

    @MainActor
    func testLoadingToTrainsDoesNotShiftLayout() throws {
        let tracked = ["direction-control", "favorites-section", "favorite-GRV"]

        let loadingApp = launch(scenario: "loading", location: "40.7190,-74.0430")
        XCTAssertTrue(element(loadingApp, "state-loading").waitForExistence(timeout: timeout))
        let loadingFrames = try frames(loadingApp, tracked)
        attachScreenshot(loadingApp, "loading-layout")
        loadingApp.terminate()

        let trainsApp = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(trainsApp, "next-train").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(trainsApp, "following-train").exists)
        let trainsFrames = try frames(trainsApp, tracked)
        try assertFramesEqual(loadingFrames, trainsFrames, tracked: tracked, label: "loading → trains")
        assertCompactGap(following: element(trainsApp, "following-train").frame, favorites: try XCTUnwrap(trainsFrames["favorites-section"]), label: "loaded trains")
    }

    // MARK: Helpers

    @MainActor
    private func assertCompactGap(following: CGRect, favorites: CGRect, label: String) {
        let gap = favorites.minY - following.maxY
        XCTAssertGreaterThanOrEqual(gap, 8, "Favorites overlaps following card in \(label) (gap: \(gap))")
        XCTAssertLessThanOrEqual(gap, maxGapToFavorites, "Dead space between following card and Favorites in \(label): \(gap) pt > \(maxGapToFavorites) pt")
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
            let first = try XCTUnwrap(a[id], id)
            let second = try XCTUnwrap(b[id], id)
            XCTAssertEqual(first.minX, second.minX, accuracy: 0.5, "\(id) x moved when \(label)")
            XCTAssertEqual(first.minY, second.minY, accuracy: 0.5, "\(id) y moved when \(label)")
            XCTAssertEqual(first.width, second.width, accuracy: 0.5, "\(id) width changed when \(label)")
            XCTAssertEqual(first.height, second.height, accuracy: 0.5, "\(id) height changed when \(label)")
        }
    }
}
