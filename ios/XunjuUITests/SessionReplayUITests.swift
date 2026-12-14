import XCTest

@MainActor
final class SessionReplayUITests: XCTestCase {
    private func launch(_ options: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--component-review", "session-replay"] + options
        app.launch()
        let toggle = app.switches["settings.replay"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.staticTexts["replay.indicator"].exists)
        return app
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func assertNoRecordingBadge(_ app: XCUIApplication) {
        XCTAssertFalse(app.staticTexts["replay.indicator"].exists)
        XCTAssertFalse(app.staticTexts["录制中"].exists)
        XCTAssertFalse(app.staticTexts["REC"].exists)
    }

    private func tapSwitch(_ app: XCUIApplication) {
        let toggle = app.switches["settings.replay"]
        XCTAssertTrue(toggle.isHittable)
        // MPSwitchStyle places its 51 pt switch at the trailing edge of the row.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -25.5, dy: 0)).tap()
    }

    private func showConsent(_ app: XCUIApplication, title: String = "允许分享使用数据吗？") {
        tapSwitch(app)
        XCTAssertTrue(app.alerts[title].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["replay.indicator"].exists)
    }

    private func accept(_ app: XCUIApplication, button: String = "允许") {
        let alert = app.alerts.firstMatch
        alert.buttons[button].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        XCTAssertEqual(app.switches["settings.replay"].value as? String, "1")
        assertNoRecordingBadge(app)
    }

    func testDeclineThenConsentAndStopWithSameSwitch() {
        let app = launch()
        let toggle = app.switches["settings.replay"]
        let originalY = toggle.frame.minY
        XCTAssertEqual(toggle.label, "分享使用数据")
        capture("replay-01-off", app)
        showConsent(app)
        capture("replay-02-consent", app)
        app.alerts.firstMatch.buttons["不允许"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 3))
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.staticTexts["replay.indicator"].exists)
        showConsent(app)
        accept(app)
        XCTAssertEqual(toggle.frame.minY, originalY, accuracy: 1)
        capture("replay-03-enabled", app)
        tapSwitch(app)
        assertNoRecordingBadge(app)
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        capture("replay-04-stopped", app)
    }

    func testEnglishStopsOnBackgroundWithoutResuming() {
        let app = launch("--replay-english")
        let toggle = app.switches["settings.replay"]
        XCTAssertEqual(toggle.label, "Share usage data")
        showConsent(app, title: "Allow sharing usage data?")
        XCTAssertTrue(app.alerts.firstMatch.buttons["Allow"].exists)
        capture("replay-05-english", app)
        accept(app, button: "Allow")
        capture("replay-06-english-on", app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.staticTexts["replay.indicator"].exists)
    }

    func testLocalSDKEmitsFrameAndTouchWithSyntheticHouse() throws {
        let app = launch("--replay-example")
        showConsent(app)
        accept(app)
        let sample = app.buttons["replay.review.tap"]
        XCTAssertTrue(sample.waitForExistence(timeout: 10), "Expected both a replay frame and an active SDK")
        XCTAssertTrue(sample.isHittable)
        assertNoRecordingBadge(app)
        capture("replay-07-synthetic", app)
        let target = sample.frame
        sample.tap()
        XCTAssertEqual(sample.label, "已选示例")
        let preview = app.buttons["replay.review.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 8), "No replay touch record received")
        let position = try XCTUnwrap(preview.value as? String).split(separator: ",").compactMap { Int($0) }
        XCTAssertEqual(position.count, 2)
        XCTAssertTrue(target.contains(CGPoint(x: position[0], y: position[1])), "Replay touch missed the sample button")
        preview.tap()
        XCTAssertTrue(app.images["replay.review.frame"].waitForExistence(timeout: 4))
        capture("replay-08-sdk-frame", app)
    }
}
