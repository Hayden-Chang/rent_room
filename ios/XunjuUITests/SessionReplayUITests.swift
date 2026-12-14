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
        XCTAssertLessThanOrEqual(toggle.frame.height, 51, "Expected the standard 50 pt settings row without a subtitle")
        assertNoPromptOrBadge(app)
        return app
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func assertNoPromptOrBadge(_ app: XCUIApplication) {
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(app.staticTexts["replay.indicator"].exists)
        XCTAssertFalse(app.staticTexts["录制中"].exists)
        XCTAssertFalse(app.staticTexts["REC"].exists)
    }

    private func tapSwitch(_ app: XCUIApplication, expectOn: Bool) {
        let toggle = app.switches["settings.replay"]
        XCTAssertTrue(toggle.isHittable)
        // MPSwitchStyle places its 51 pt switch at the trailing edge of the row.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -25.5, dy: 0)).tap()
        assertNoPromptOrBadge(app)
        XCTAssertEqual(toggle.value as? String, expectOn ? "1" : "0")
    }

    func testOneTapEnablesAndDisablesSharingWithoutPrompt() {
        let app = launch()
        let toggle = app.switches["settings.replay"]
        let originalFrame = toggle.frame
        XCTAssertEqual(toggle.label, "分享使用数据")
        capture("replay-01-off", app)
        tapSwitch(app, expectOn: true)
        XCTAssertEqual(toggle.frame.minY, originalFrame.minY, accuracy: 1)
        XCTAssertEqual(toggle.frame.height, originalFrame.height, accuracy: 1)
        capture("replay-02-enabled", app)
        tapSwitch(app, expectOn: false)
        capture("replay-03-stopped", app)
    }

    func testEnglishStopsOnBackgroundWithoutResuming() {
        let app = launch("--replay-english")
        let toggle = app.switches["settings.replay"]
        XCTAssertEqual(toggle.label, "Share usage data")
        capture("replay-04-english-off", app)
        tapSwitch(app, expectOn: true)
        capture("replay-05-english-on", app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        assertNoPromptOrBadge(app)
        capture("replay-06-english-return", app)
    }

    private func launchForFirstVisit(english: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--component-review", "session-replay", "--replay-launch", UUID().uuidString]
        if english { app.launchArguments.append("--replay-english") }
        app.launch()
        return app
    }

    private func finishSetup(_ app: XCUIApplication) {
        let next = app.buttons["setup.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(app.buttons["setup.mode.simple"].waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(app.buttons["home.add"].waitForExistence(timeout: 5))
        assertNoPromptOrBadge(app)
    }

    private func checkSettings(_ app: XCUIApplication, enabled: Bool) {
        app.buttons["tab.我的"].tap()
        let toggle = app.switches["settings.replay"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, enabled ? "1" : "0")
        assertNoPromptOrBadge(app)
    }

    func testLaunchAsksBeforeSetupAndCreatingHouseDoesNotAskAgain() {
        let app = launchForFirstVisit()
        let alert = app.alerts["允许分享使用数据吗？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.staticTexts["共享其他非个人数据以改进应用。随时在“设置”中将其关闭。"].exists)
        XCTAssertTrue(alert.buttons["不允许"].exists)
        capture("replay-09-launch", app)
        alert.buttons["允许"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        assertNoPromptOrBadge(app)
        capture("replay-10-after-allow", app)
        finishSetup(app)
        app.buttons["home.add"].tap()
        XCTAssertTrue(app.buttons["prompt.confirm"].waitForExistence(timeout: 5))
        assertNoPromptOrBadge(app)
        app.buttons["prompt.confirm"].tap()
        XCTAssertTrue(app.buttons["mp.home.add"].waitForExistence(timeout: 5))
        assertNoPromptOrBadge(app)
        capture("replay-11-first-house", app)
        checkSettings(app, enabled: true)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["mp.home.add"].waitForExistence(timeout: 10))
        assertNoPromptOrBadge(app)
        checkSettings(app, enabled: false)
    }

    func testLaunchDeclineDoesNotRepeatAfterBackgroundOrRelaunch() {
        let app = launchForFirstVisit(english: true)
        let alert = app.alerts["Allow sharing usage data?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        capture("replay-12-launch-english", app)
        alert.buttons["Don’t Allow"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.buttons["setup.next"].waitForExistence(timeout: 5))
        assertNoPromptOrBadge(app)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["setup.next"].waitForExistence(timeout: 10))
        assertNoPromptOrBadge(app)
        capture("replay-13-relaunch", app)
        finishSetup(app)
        checkSettings(app, enabled: false)
        tapSwitch(app, expectOn: true)
    }

    func testLocalSDKEmitsFrameAndTouchWithSyntheticHouse() throws {
        let app = launch("--replay-example")
        tapSwitch(app, expectOn: true)
        let sample = app.buttons["replay.review.tap"]
        XCTAssertTrue(sample.waitForExistence(timeout: 10), "Expected both a replay frame and an active SDK")
        XCTAssertTrue(sample.isHittable)
        assertNoPromptOrBadge(app)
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
