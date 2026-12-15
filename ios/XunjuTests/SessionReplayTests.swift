import XCTest
@testable import Xunju

@MainActor
final class SessionReplayTests: XCTestCase {
    func testOldMapConfigurationHasNoReplayAndInvalidProjectsStayOff() throws {
        let data = Data(#"{"tiandituKey":"map"}"#.utf8)
        let legacy = try JSONDecoder().decode(NativeConfiguration.self, from: data)
        XCTAssertEqual(legacy.tiandituKey, "map")
        XCTAssertNil(legacy.replay)
        for token in ["", "phc_", "phx_personal", "phc_bad key"] {
            XCTAssertNil(ReplayProject(projectToken: token, host: "https://example.invalid").configuration())
        }
        for host in ["", "https:///path", "http://example.invalid", "https://name@example.invalid", "https://example.invalid/?key=a"] {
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
        XCTAssertEqual(config.sessionReplayConfig.captureMethod, .gpu)
        XCTAssertTrue(config.sessionReplayConfig.captureTouches)
        XCTAssertTrue(config.sessionReplayConfig.maskAllImages)
        XCTAssertTrue(config.sessionReplayConfig.maskAllTextInputs)
        XCTAssertTrue(config.sessionReplayConfig.maskAllSandboxedViews)
        XCTAssertFalse(config.sessionReplayConfig.captureNetworkTelemetry)
        XCTAssertFalse(config.sessionReplayConfig.captureLogs)
        XCTAssertTrue(config.personProfiles == .never)
        XCTAssertFalse(config.setDefaultPersonProperties)
        XCTAssertTrue(config.disableGeoIp)
        XCTAssertFalse(config.captureScreenViews || config.captureApplicationLifecycleEvents)
        XCTAssertFalse(config.captureElementInteractions || config.captureSwiftUIElementInteractions)
        XCTAssertFalse(config.rageClickConfig.enabled || config.captureAutocaptureElementText)
        XCTAssertFalse(config.capturePushNotificationOpened || config.capturePushNotificationSubscriptions)
        XCTAssertFalse(config.surveys || config.errorTrackingConfig.autoCapture)
    }

    func testOnlyForegroundConsentAttemptsSetupAndMissingConfigKeepsSwitchOff() {
        var attempts = 0
        let session = ReplaySession { attempts += 1; return nil }
        XCTAssertFalse(session.enabled)
        session.stop()
        session.consent(isForeground: false)
        XCTAssertFalse(session.enabled)
        XCTAssertEqual(attempts, 0)
        session.consent(isForeground: true)
        XCTAssertEqual(attempts, 1)
        XCTAssertFalse(session.enabled)
        XCTAssertFalse(session.recording)
    }

    func testFirstConfiguredLaunchAsksOnceAndDoesNotStartOrRestoreSharing() throws {
        let suite = "ReplayTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "usage-sharing.launch-prompt-shown") // Old builds never saved consent.
        let unconfigured = ReplaySession(defaults: defaults) { nil }
        XCTAssertFalse(unconfigured.isAvailable)
        unconfigured.offerSharingOnLaunch(canPresent: true)
        XCTAssertFalse(unconfigured.showsLaunchPrompt)

        let project = ReplayProject(projectToken: "phc_test", host: "https://replay.invalid")
        let session = ReplaySession(defaults: defaults) { project.configuration() }
        XCTAssertTrue(session.isAvailable)
        session.offerSharingOnLaunch(canPresent: false)
        XCTAssertFalse(session.showsLaunchPrompt)
        session.offerSharingOnLaunch(canPresent: true)
        XCTAssertTrue(session.showsLaunchPrompt)
        XCTAssertFalse(session.enabled)
        XCTAssertFalse(session.recording)
        session.stop()
        session.offerSharingOnLaunch(canPresent: true)
        XCTAssertFalse(session.showsLaunchPrompt)

        let nextSession = ReplaySession(defaults: defaults) { project.configuration() }
        nextSession.offerSharingOnLaunch(canPresent: true)
        XCTAssertFalse(nextSession.showsLaunchPrompt)
        XCTAssertFalse(nextSession.enabled)
    }

    #if DEBUG
    func testReviewRequiresExplicitReplayRoute() {
        XCTAssertNil(ReviewSurface.parse(["--replay-example"]))
        XCTAssertNil(ReviewSurface.parse(["--replay-checklist"]))
        XCTAssertNil(ReviewSurface.parse(["--replay-fixture"]))
        XCTAssertNil(ReviewSurface.parse(["--component-review", "replay"]))
        XCTAssertEqual(ReviewSurface.parse(["--component-review", "session-replay"]), .sessionReplay)
    }
    #endif
}
