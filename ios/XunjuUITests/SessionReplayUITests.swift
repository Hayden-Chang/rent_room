import UIKit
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

    func testEnglishResumesAfterBackground() {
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
        XCTAssertEqual(toggle.value as? String, "1")
        assertNoPromptOrBadge(app)
        capture("replay-06-english-return", app)
    }

    private func launchApp(english: Bool = false, returning: Bool = false, configured: Bool = true) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--business-test", UUID().uuidString,
            "-AppleLanguages", english ? "(en)" : "(zh-Hans)", "-AppleLocale", english ? "en_US" : "zh_CN"]
        if returning { app.launchArguments.append("--returning-business-fixture") }
        if configured { app.launchArguments.append("--replay-fixture") }
        app.launch()
        return app
    }

    private func dismissCurrency(_ app: XCUIApplication) {
        let decline = app.buttons["currency.prompt.decline"]
        XCTAssertTrue(decline.waitForExistence(timeout: 10))
        // The currency overlay itself has .isModal and appears as an XCTest alert.
        XCTAssertTrue(decline.isHittable)
        XCTAssertFalse(app.alerts["允许分享使用数据吗？"].exists)
        XCTAssertFalse(app.alerts["Allow sharing usage data?"].exists)
        decline.tap()
        XCTAssertTrue(decline.waitForNonExistence(timeout: 5))
    }

    private func finishSetup(_ app: XCUIApplication) {
        let next = app.buttons["setup.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        XCTAssertTrue(app.buttons["setup.mode.simple"].waitForExistence(timeout: 5))
        app.buttons["setup.mode.simple"].tap()
        next.tap()
        dismissCurrency(app)
        XCTAssertTrue(app.buttons["home.add"].waitForExistence(timeout: 5))
        assertNoPromptOrBadge(app)
    }

    private func checkSettings(_ app: XCUIApplication, enabled: Bool) {
        let tab = app.buttons["tab.我的"]
        XCTAssertTrue(tab.waitForExistence(timeout: 5))
        tab.tap()
        let toggle = app.switches["settings.replay"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        for _ in 0..<3 {
            if toggle.isHittable && toggle.frame.maxY < tab.frame.minY { break }
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(toggle.isHittable)
        XCTAssertLessThan(toggle.frame.maxY, tab.frame.minY)
        XCTAssertLessThanOrEqual(toggle.frame.height, 51)
        XCTAssertEqual(toggle.value as? String, enabled ? "1" : "0")
        assertNoPromptOrBadge(app)
    }

    func testLaunchAsksBeforeSetupAndCreatingHouseDoesNotAskAgain() {
        let app = launchApp()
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
        checkSettings(app, enabled: true)
        XCTAssertEqual(app.switches["settings.replay"].label, "分享使用数据")
        capture("replay-11-settings-on", app)
        tapSwitch(app, expectOn: false)
        capture("replay-12-settings-off", app)
        tapSwitch(app, expectOn: true)
        app.buttons["tab.房源"].tap()
        XCTAssertTrue(app.buttons["home.add"].waitForExistence(timeout: 5))
        // Presenting and dismissing the full-screen naming form does not end a foreground visit.
        app.buttons["home.add"].tap()
        XCTAssertTrue(app.buttons["prompt.confirm"].waitForExistence(timeout: 5))
        app.navigationBackButton.tap()
        XCTAssertTrue(app.buttons["home.add"].waitForExistence(timeout: 5))
        checkSettings(app, enabled: true)
        app.buttons["tab.房源"].tap()
        app.buttons["home.add"].tap()
        XCTAssertTrue(app.buttons["prompt.confirm"].waitForExistence(timeout: 5))
        assertNoPromptOrBadge(app)
        app.buttons["prompt.confirm"].tap()
        XCTAssertTrue(app.staticTexts["coach.title"].waitForExistence(timeout: 8))
        assertNoPromptOrBadge(app)
        capture("replay-13-first-house", app)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["home.add"].waitForExistence(timeout: 10))
        assertNoPromptOrBadge(app)
        checkSettings(app, enabled: true)
        tapSwitch(app, expectOn: false)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["home.add"].waitForExistence(timeout: 10))
        assertNoPromptOrBadge(app)
        checkSettings(app, enabled: false)
    }

    func testLaunchDeclineDoesNotRepeatAfterBackgroundOrRelaunch() {
        let app = launchApp(english: true)
        let alert = app.alerts["Allow sharing usage data?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        capture("replay-14-launch-english", app)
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
        capture("replay-15-relaunch", app)
        finishSetup(app)
        checkSettings(app, enabled: false)
        tapSwitch(app, expectOn: true)
        capture("replay-16-settings-en", app)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.switches["settings.replay"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["settings.replay"].value as? String, "1")
        assertNoPromptOrBadge(app)
    }

    func testReturningUserOnlyAskedOnceConfigurationIsAvailable() {
        let app = launchApp(returning: true, configured: false)
        dismissCurrency(app)
        XCTAssertTrue(app.buttons["tab.我的"].waitForExistence(timeout: 5))
        app.buttons["tab.我的"].tap()
        XCTAssertTrue(app.buttons["local-settings.permissions"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["settings.replay"].exists)
        assertNoPromptOrBadge(app)
        app.terminate()
        app.launchArguments.append("--replay-fixture")
        app.launch()
        let alert = app.alerts["允许分享使用数据吗？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        capture("replay-17-returning", app)
        alert.buttons["不允许"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        checkSettings(app, enabled: false)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["tab.我的"].waitForExistence(timeout: 10))
        assertNoPromptOrBadge(app)
    }

    func testReturningUserFinishesCurrencyBeforeSharingPrompt() {
        let app = launchApp(returning: true)
        dismissCurrency(app)
        let alert = app.alerts["允许分享使用数据吗？"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["不允许"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        checkSettings(app, enabled: false)
    }

    // Compare the colored glyphs in the fixture with the SDK's own decoded snapshot.
    private func markers(_ app: XCUIApplication) throws -> (icon: Int, title: Int, note: Int) {
        let image = try XCTUnwrap(app.screenshot().image.cgImage)
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var icon = 0, title = 0, note = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = pixels[i], g = pixels[i + 1], b = pixels[i + 2]
            if r < 100 && g > 155 && b > 205 { icon += 1 }
            if r > 210 && g > 95 && g < 190 && b < 70 { title += 1 }
            if r > 140 && g < 115 && b > 165 { note += 1 }
        }
        return (icon, title, note)
    }

    func testLocalSDKEmitsFrameAndTouchWithSyntheticHouse() throws {
        let app = launch("--replay-example")
        tapSwitch(app, expectOn: true)
        let sample = app.buttons["replay.review.tap"]
        XCTAssertTrue(sample.waitForExistence(timeout: 10), "Expected both a replay frame and an active SDK")
        XCTAssertTrue(sample.isHittable)
        assertNoPromptOrBadge(app)
        capture("replay-07-synthetic", app)
        let original = try markers(app)
        XCTAssertGreaterThan(original.note, 50)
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
        let replay = try markers(app)
        XCTAssertEqual(replay.note, 0)
        XCTAssertGreaterThan(replay.icon, 50)
        XCTAssertGreaterThan(replay.title, 50)
    }
}
