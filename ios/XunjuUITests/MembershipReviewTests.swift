import XCTest

@MainActor final class MembershipReviewTests: XCTestCase {
    private let app = XCUIApplication()
    private var buy: XCUIElement { app.buttons["membership.purchase"] }
    private var balance: XCUIElement { app.staticTexts["membership.balance"] }
    private var restore: XCUIElement { app.buttons["membership.restore"] }

    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch() {
        app.launchArguments = ["--component-review", "membership", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(buy.waitForExistence(timeout: 10))
    }

    private func state(_ name: String) {
        app.buttons["review.membership.state"].tap()
        app.buttons[name].tap()
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testFreeAndPlanSelection() {
        launch()
        XCTAssertTrue(balance.label.contains("2"))
        XCTAssertTrue(buy.isHittable)
        XCTAssertEqual(buy.label, "订阅年会员 · ¥24/年")
        XCTAssertTrue(app.staticTexts["开通会员，无限房源数量"].exists)
        XCTAssertFalse(app.staticTexts["membership.terms"].exists)
        XCTAssertTrue(restore.isHittable)
        capture("free-year")
        app.buttons["membership.week"].tap()
        XCTAssertEqual(buy.label, "订阅周会员 · ¥6/周")
        capture("free-week")
        app.buttons["membership.lifetime"].tap()
        XCTAssertEqual(buy.label, "永久买断 · ¥48")
        XCTAssertFalse(app.staticTexts["membership.terms"].exists)
        capture("lifetime-selected")
        buy.tap()
        XCTAssertFalse(buy.isEnabled)
        XCTAssertFalse(restore.isEnabled)
        XCTAssertEqual(app.staticTexts["review.membership.event"].label, "lifetime")
        capture("purchasing")
        state("英文")
        app.buttons["membership.year"].tap()
        XCTAssertEqual(buy.label, "Subscribe · $3.99/year")
        capture("english")
    }

    func testActiveExpiredAndLegacyAccess() {
        launch()
        state("老用户")
        XCTAssertTrue(balance.label.contains("8"))
        XCTAssertTrue(app.staticTexts["剩余房源点数"].exists)
        XCTAssertTrue(buy.isEnabled)
        capture("old-pack")
        state("订阅中")
        XCTAssertEqual(balance.label, "无限点数")
        XCTAssertEqual(buy.label, "管理当前订阅")
        capture("active")
        buy.tap()
        XCTAssertEqual(app.staticTexts["review.membership.event"].label, "manage")
        app.buttons["membership.week"].tap()
        XCTAssertEqual(buy.label, "切换为周会员 · ¥6/周")
        XCTAssertTrue(app.buttons["membership.manage"].exists)
        capture("switch-week")
        app.buttons["membership.lifetime"].tap()
        XCTAssertEqual(buy.label, "永久买断 · ¥48")
        capture("active-buyout")
        buy.tap()
        XCTAssertEqual(app.staticTexts["review.membership.event"].label, "lifetime")
        state("已到期")
        XCTAssertTrue(balance.label.contains("0"))
        XCTAssertTrue(buy.isEnabled)
        capture("expired")
        state("到期有余额")
        XCTAssertTrue(balance.label.contains("6"))
        XCTAssertTrue(buy.isEnabled)
        capture("paid-after-expiry")
        state("买断有订阅")
        XCTAssertTrue(app.buttons["membership.manage"].isHittable)
        XCTAssertFalse(buy.exists)
        capture("lifetime-manage")
        state("已买断")
        XCTAssertFalse(app.buttons["membership.manage"].exists)
        XCTAssertEqual(balance.label, "无限点数")
        XCTAssertFalse(buy.exists)
        capture("lifetime")
    }

    func testPendingRestoreAndShortage() {
        launch()
        state("不可用")
        XCTAssertFalse(buy.isEnabled)
        capture("unavailable")
        state("待确认")
        XCTAssertFalse(buy.isEnabled)
        XCTAssertTrue(app.staticTexts["membership.pending"].exists)
        capture("pending")
        if !restore.isHittable { app.swipeUp() }
        restore.tap()
        XCTAssertFalse(restore.isEnabled)
        XCTAssertEqual(app.staticTexts["review.membership.event"].label, "restore")
        state("恢复失败")
        XCTAssertTrue(app.staticTexts["membership.error"].exists)
        XCTAssertTrue(balance.label.contains("2"))
        capture("restore-error")
        state("用完")
        let message = app.otherElements["xiaoda.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 4))
        let complete = expectation(for: NSPredicate(format: "value == %@", "完整显示"), evaluatedWith: message)
        wait(for: [complete], timeout: 4)
        XCTAssertTrue(balance.label.contains("0"))
        capture("empty-create")
    }
}
