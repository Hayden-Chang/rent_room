import XCTest

@MainActor
final class SessionReplayUITests: XCTestCase {
    private func launch(_ options: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--component-review", "session-replay"] + options
        app.launch()
        XCTAssertTrue(app.buttons["replay.request"].waitForExistence(timeout: 10))
        return app
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func showConsent(_ app: XCUIApplication) {
        app.buttons["replay.request"].tap()
        XCTAssertTrue(app.buttons["replay.agree"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["replay.indicator.stop"].exists)
    }

    private func accept(_ app: XCUIApplication) {
        app.buttons["replay.agree"].tap()
        XCTAssertTrue(app.buttons["replay.indicator.stop"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["replay.stop"].exists)
    }

    func testDeclineThenConsentAndStopFromIndicator() {
        let app = launch()
        XCTAssertFalse(app.buttons["replay.indicator.stop"].exists)
        capture("replay-01-off", app)
        showConsent(app)
        capture("replay-02-consent", app)
        app.buttons["replay.decline"].tap()
        XCTAssertTrue(app.buttons["replay.decline"].waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.buttons["replay.indicator.stop"].exists)
        showConsent(app)
        accept(app)
        capture("replay-03-enabled", app)
        app.buttons["replay.indicator.stop"].tap()
        XCTAssertTrue(app.buttons["replay.request"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["replay.indicator.stop"].exists)
        capture("replay-04-stopped", app)
    }

    func testEnglishStopsOnBackgroundWithoutResuming() {
        let app = launch("--replay-english")
        XCTAssertEqual(app.buttons["replay.request"].label, "Enable")
        showConsent(app)
        XCTAssertEqual(app.buttons["replay.agree"].label, "Agree and enable")
        capture("replay-05-english", app)
        accept(app)
        capture("replay-06-english-on", app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.buttons["replay.request"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["replay.indicator.stop"].exists)
    }

    func testLocalSDKEmitsFrameAndTouchWithSyntheticHouse() {
        let app = launch("--replay-example")
        showConsent(app)
        accept(app)
        let sample = app.buttons["replay.review.tap"]
        XCTAssertTrue(sample.waitForExistence(timeout: 10), "No encoded replay screenshot received")
        capture("replay-07-synthetic", app)
        sample.tap()
        let preview = app.buttons["replay.review.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 8), "No replay touch record received")
        preview.tap()
        XCTAssertTrue(app.images["replay.review.frame"].waitForExistence(timeout: 4))
        capture("replay-08-sdk-frame", app)
    }
}
