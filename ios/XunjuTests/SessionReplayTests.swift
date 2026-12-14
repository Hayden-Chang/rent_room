import XCTest
@testable import Xunju

@MainActor
final class SessionReplayTests: XCTestCase {
    func testOldMapConfigurationHasNoReplayAndInvalidProjectsStayOff() throws {
        let data = Data(#"{"tiandituKey":"map"}"#.utf8)
        let legacy = try JSONDecoder().decode(NativeConfiguration.self, from: data)
        XCTAssertEqual(legacy.tiandituKey, "map")
        XCTAssertNil(legacy.replay)
        for token in ["", "phc_", "phx_personal"] {
            XCTAssertNil(ReplayProject(projectToken: token, host: "https://example.invalid").configuration())
        }
        for host in ["", "http://example.invalid", "https://name@example.invalid", "https://example.invalid/?key=a"] {
            XCTAssertNil(ReplayProject(projectToken: "phc_test", host: host).configuration())
        }
    }

    func testProjectConfiguresMaskedReplayWithoutExtraCapture() throws {
        let data = Data(#"{"tiandituKey":"","replay":{"projectToken":"phc_demo","host":"https://eu.i.posthog.com"}}"#.utf8)
        let project = try JSONDecoder().decode(NativeConfiguration.self, from: data)
        let config = try XCTUnwrap(project.replay?.configuration())
        XCTAssertEqual(config.host.absoluteString, "https://eu.i.posthog.com")
        XCTAssertTrue(config.sessionReplay)
        XCTAssertTrue(config.enableSwizzling)
        XCTAssertTrue(config.sessionReplayConfig.captureTouches)
        XCTAssertTrue(config.sessionReplayConfig.maskAllImages)
        XCTAssertTrue(config.sessionReplayConfig.maskAllTextInputs)
        XCTAssertTrue(config.sessionReplayConfig.maskAllSandboxedViews)
        XCTAssertFalse(config.sessionReplayConfig.captureNetworkTelemetry)
        XCTAssertFalse(config.sessionReplayConfig.captureLogs)
        XCTAssertTrue(config.personProfiles == .never)
        XCTAssertTrue(config.disableGeoIp)
        XCTAssertFalse(config.captureScreenViews || config.captureApplicationLifecycleEvents)
        XCTAssertFalse(config.captureElementInteractions || config.captureSwiftUIElementInteractions)
        XCTAssertFalse(config.rageClickConfig.enabled || config.captureAutocaptureElementText)
        XCTAssertFalse(config.capturePushNotificationOpened || config.capturePushNotificationSubscriptions)
        XCTAssertFalse(config.surveys || config.errorTrackingConfig.autoCapture)
    }

    func testConsentAndVisibleIndicatorAreBothNecessaryAndMissingConfigFailsClosed() {
        var attempts = 0
        let session = ReplaySession { attempts += 1; return nil }
        session.indicatorAppeared()
        session.consent()
        XCTAssertEqual(attempts, 0)
        session.stop()
        session.indicatorAppeared()
        XCTAssertEqual(attempts, 0)
        session.consent()
        session.indicatorAppeared()
        XCTAssertEqual(attempts, 1)
        XCTAssertFalse(session.enabled)
        XCTAssertFalse(session.recording)
    }

    #if DEBUG
    func testReviewRequiresExplicitReplayRoute() {
        XCTAssertNil(ReviewSurface.parse(["--replay-example"]))
        XCTAssertNil(ReviewSurface.parse(["--component-review", "replay"]))
        XCTAssertEqual(ReviewSurface.parse(["--component-review", "session-replay"]), .sessionReplay)
    }
    #endif
}
