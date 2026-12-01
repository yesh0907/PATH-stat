import XCTest

/// Layout stability & compact spacing: switching direction, moving from trains to singleTrain,
/// failed refreshes, and in-app loading → trains must not shift the direction control or train
/// cards; `noTrains` may shrink to the shorter empty card while keeping header, direction control,
/// trip title, and board top fixed; and no dead space / off-screen height may appear.
final class LayoutUITests: PATHStatUITestCase {
    @MainActor
    func testSwitchingDirectionDoesNotShiftLayout() throws {
        let app = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(app, "next-train").waitForExistence(timeout: timeout))
        // The Grove St default is the first quick pick, Work; start the layout checks on 33rd St.
        XCTAssertTrue(element(app, "destination-23S").isSelected)
        element(app, "destination-33S").tap()
        wait(for: element(app, "destination-33S"), "isSelected == true")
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
    func testScheduledFollowingCardKeepsFollowingSlotFrame() throws {
        let tracked = ["direction-control", "next-train"]
        for (contentSize, label) in [(String?.none, "default"), ("UICTContentSizeCategoryAccessibilityXXXL", "accessibility")] {
            let trainsApp = launch(scenario: "trains", location: "40.7190,-74.0430", contentSize: contentSize)
            XCTAssertTrue(element(trainsApp, "following-train").waitForExistence(timeout: timeout))
            let trainsFrames = try frames(trainsApp, tracked + ["following-train"])
            trainsApp.terminate()

            let app = launch(scenario: "singleTrainScheduled", location: "40.7190,-74.0430", contentSize: contentSize)
            let scheduled = element(app, "following-train-scheduled")
            XCTAssertTrue(scheduled.waitForExistence(timeout: timeout))
            XCTAssertFalse(element(app, "following-train-placeholder").exists)
            XCTAssertFalse(element(app, "following-train").exists)
            XCTAssertTrue(scheduled.label.hasPrefix("Following train, scheduled to World Trade Center"), scheduled.label)
            let scheduledFrames = try frames(app, tracked)
            try assertFramesEqual(trainsFrames, scheduledFrames, tracked: tracked, label: "\(label) trains vs scheduled following")
            assertFrameEqual(
                try XCTUnwrap(trainsFrames["following-train"]), scheduled.frame,
                label: "\(label) following card vs scheduled following card"
            )
            assertOnScreen(app, scheduled.frame, "following-train-scheduled")
            attachScreenshot(app, "scheduled-following-\(label)")
            app.terminate()
        }
    }

    @MainActor
    func testScheduleFallbackCardsKeepTrainsLayoutFrames() throws {
        for (contentSize, label) in [(String?.none, "default"), ("UICTContentSizeCategoryAccessibilityXXXL", "accessibility")] {
            let trainsApp = launch(scenario: "trains", location: "40.7190,-74.0430", contentSize: contentSize)
            XCTAssertTrue(element(trainsApp, "following-train").waitForExistence(timeout: timeout))
            let trainsFrames = try frames(trainsApp, ["direction-control", "next-train", "following-train"])
            trainsApp.terminate()

            let app = launch(scenario: "scheduleFallback", location: "40.7190,-74.0430", contentSize: contentSize)
            let next = element(app, "next-train-scheduled")
            let following = element(app, "following-train-scheduled")
            XCTAssertTrue(next.waitForExistence(timeout: timeout))
            XCTAssertTrue(following.exists)
            XCTAssertFalse(element(app, "following-train-placeholder").exists)
            let scheduledFrames = try frames(app, ["direction-control"])
            try assertFramesEqual(trainsFrames, scheduledFrames, tracked: ["direction-control"], label: "\(label) trains vs schedule fallback")
            assertFrameEqual(try XCTUnwrap(trainsFrames["next-train"]), next.frame, label: "\(label) next card vs scheduled next card")
            assertFrameEqual(
                try XCTUnwrap(trainsFrames["following-train"]), following.frame,
                label: "\(label) following card vs scheduled following card"
            )
            assertOnScreen(app, following.frame, "following-train-scheduled")
            attachScreenshot(app, "schedule-fallback-\(label)")
            app.terminate()
        }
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
        XCTAssertTrue(element(app, "destination-23S").isSelected)
        element(app, "destination-33S").tap()
        wait(for: element(app, "destination-33S"), "isSelected == true")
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
        try assertFramesEqual(on33rd, onWTC, tracked: sharedTracked, label: "in-app 33rd St → singleTrain WTC")
        try assertFramesEqual(trainsFrames, onWTC, tracked: sharedTracked, label: "trains vs singleTrain (WTC)")
        let placeholderFrame = placeholder.frame
        assertOnScreen(app, placeholderFrame, "following-train-placeholder")
        assertFrameEqual(try XCTUnwrap(on33rd["following-train"]), placeholderFrame, label: "following slot on in-app two-train → one-train")
        assertFrameEqual(trainsFollowing, placeholderFrame, label: "following placeholder vs trains following card")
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
        let chromeTracked = ["station-header", "direction-control", "trip-title"]

        let trainsApp = launch(scenario: "trains", location: "40.7190,-74.0430")
        XCTAssertTrue(element(trainsApp, "next-train").waitForExistence(timeout: timeout))
        let trainsFrames = try frames(trainsApp, tracked)
        let trainsChrome = try frames(trainsApp, chromeTracked)
        let trainsBoardMinY = element(trainsApp, "train-board").frame.minY
        trainsApp.terminate()

        // In-app failed refresh transition (same launch): fresh caption → offline-banner keeps every card fixed.
        let transitionApp = launch(scenario: "trainsThenOffline", location: "40.7190,-74.0430")
        XCTAssertTrue(element(transitionApp, "next-train").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(transitionApp, "freshness-footer").waitForExistence(timeout: timeout))
        let beforeFailure = try frames(transitionApp, tracked)
        let triggerRefresh = element(transitionApp, "debug-trigger-refresh")
        XCTAssertTrue(triggerRefresh.waitForExistence(timeout: timeout))
        triggerRefresh.tap()
        XCTAssertTrue(element(transitionApp, "offline-banner").waitForExistence(timeout: timeout))
        let afterFailure = try frames(transitionApp, tracked)
        try assertFramesEqual(beforeFailure, afterFailure, tracked: tracked, label: "in-app fresh → failed refresh")
        transitionApp.terminate()

        // Failed refresh notice on launch (`offlineWithData`) also matches `trains`.
        let offlineApp = launch(scenario: "offlineWithData", location: "40.7190,-74.0430")
        XCTAssertTrue(element(offlineApp, "offline-banner").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(offlineApp, "next-train").exists)
        let offlineFrames = try frames(offlineApp, tracked)
        try assertFramesEqual(trainsFrames, offlineFrames, tracked: tracked, label: "trains vs offlineWithData")
        offlineApp.terminate()

        // Empty-feed state may collapse to the shorter "No trains" card; only the board's height
        // may change while header, direction control, trip title, and board top stay fixed.
        let noTrainsApp = launch(scenario: "noTrains", location: "40.7190,-74.0430")
        let empty = element(noTrainsApp, "state-no-trains")
        XCTAssertTrue(empty.waitForExistence(timeout: timeout))
        let noTrainsChrome = try frames(noTrainsApp, chromeTracked)
        try assertFramesEqual(trainsChrome, noTrainsChrome, tracked: chromeTracked, label: "trains vs noTrains")
        XCTAssertEqual(empty.frame.minY, trainsBoardMinY, accuracy: 0.5, "board top shifted in noTrains")
    }

    @MainActor
    func testAccessibilityMediumLayoutStability() throws {
        try assertAccessibilityLayoutStability(
            contentSize: "UICTContentSizeCategoryAccessibilityM",
            labelPrefix: "AX1"
        )
    }

    @MainActor
    func testAccessibilityExtraExtraExtraLargeLayoutStability() throws {
        try assertAccessibilityLayoutStability(
            contentSize: "UICTContentSizeCategoryAccessibilityXXXL",
            labelPrefix: "AX5"
        )
    }

    @MainActor
    private func assertAccessibilityLayoutStability(contentSize: String, labelPrefix: String) throws {
        // 1. Direction switch near 23rd St ("Going home" ↔ "23rd St → 33rd St", Journal Square ↔ 33rd Street):
        // trip title stays single-line and both train cards keep exact frames.
        let commuteTracked = [
            "direction-control", "destination-GRV", "destination-33S", "more-destinations",
            "next-train", "following-train",
        ]
        let commuteApp = launch(scenario: "trains", location: "40.7432,-73.9925", contentSize: contentSize)
        XCTAssertTrue(element(commuteApp, "next-train").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(commuteApp, "following-train").exists)
        XCTAssertTrue(element(commuteApp, "destination-GRV").isSelected)
        let onHome = try frames(commuteApp, commuteTracked)
        attachScreenshot(commuteApp, "\(labelPrefix)-23rd-home")

        element(commuteApp, "destination-33S").tap()
        wait(for: element(commuteApp, "destination-33S"), "isSelected == true")
        let on33rd = try frames(commuteApp, commuteTracked)
        try assertFramesEqual(onHome, on33rd, tracked: commuteTracked, label: "\(labelPrefix) 23rd St Home → 33rd St")
        attachScreenshot(commuteApp, "\(labelPrefix)-23rd-33rd")

        element(commuteApp, "destination-GRV").tap()
        wait(for: element(commuteApp, "destination-GRV"), "isSelected == true")
        let backHome = try frames(commuteApp, commuteTracked)
        try assertFramesEqual(onHome, backHome, tracked: commuteTracked, label: "\(labelPrefix) 23rd St 33rd St → Home")
        commuteApp.terminate()

        // 2. In-app one-train transition at Grove St (33rd St with 2 trains → WTC with 1 train placeholder):
        // direction control, next card, and following slot keep exact frames.
        let oneTrainApp = launch(scenario: "singleTrain", location: "40.7190,-74.0430", contentSize: contentSize)
        XCTAssertTrue(element(oneTrainApp, "next-train").waitForExistence(timeout: timeout))
        element(oneTrainApp, "destination-33S").tap()
        wait(for: element(oneTrainApp, "destination-33S"), "isSelected == true")
        XCTAssertTrue(element(oneTrainApp, "following-train").waitForExistence(timeout: timeout))
        let twoTrainFrames = try frames(oneTrainApp, ["direction-control", "next-train", "following-train"])

        element(oneTrainApp, "more-destinations").tap()
        let wtc = element(oneTrainApp, "menu-destination-WTC")
        XCTAssertTrue(wtc.waitForExistence(timeout: timeout))
        wtc.tap()
        wait(for: element(oneTrainApp, "more-destinations"), "label CONTAINS 'selected WTC'")
        let placeholder = element(oneTrainApp, "following-train-placeholder")
        XCTAssertTrue(placeholder.waitForExistence(timeout: timeout))
        let oneTrainFrames = try frames(oneTrainApp, ["direction-control", "next-train"])
        try assertFramesEqual(twoTrainFrames, oneTrainFrames, tracked: ["direction-control", "next-train"], label: "\(labelPrefix) in-app two-train → one-train")
        assertFrameEqual(
            try XCTUnwrap(twoTrainFrames["following-train"]),
            placeholder.frame,
            label: "\(labelPrefix) following slot on two-train → one-train"
        )
        attachScreenshot(oneTrainApp, "\(labelPrefix)-single-train")
        oneTrainApp.terminate()

        // 3. In-app failed refresh at Grove St → 33rd St: fresh caption → offline-banner keeps exact frames.
        let offlineTracked = ["direction-control", "next-train", "following-train"]
        let offlineApp = launch(scenario: "trainsThenOffline", location: "40.7190,-74.0430", contentSize: contentSize)
        XCTAssertTrue(element(offlineApp, "next-train").waitForExistence(timeout: timeout))
        XCTAssertTrue(element(offlineApp, "freshness-footer").waitForExistence(timeout: timeout))
        let freshCaptionHeight = element(offlineApp, "freshness-footer").frame.height
        let beforeRefresh = try frames(offlineApp, offlineTracked)
        let triggerRefresh = element(offlineApp, "debug-trigger-refresh")
        XCTAssertTrue(triggerRefresh.waitForExistence(timeout: timeout))
        triggerRefresh.tap()
        let banner = element(offlineApp, "offline-banner")
        XCTAssertTrue(banner.waitForExistence(timeout: timeout))
        let afterRefresh = try frames(offlineApp, offlineTracked)
        try assertFramesEqual(beforeRefresh, afterRefresh, tracked: offlineTracked, label: "\(labelPrefix) in-app fresh → failed refresh")
        XCTAssertEqual(banner.frame.height, freshCaptionHeight, accuracy: 0.5, "\(labelPrefix) offline-banner height differs from freshness caption")
        attachScreenshot(offlineApp, "\(labelPrefix)-offline")
        offlineApp.terminate()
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
