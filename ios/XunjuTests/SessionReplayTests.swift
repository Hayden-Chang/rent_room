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

    func testFirstRealCreationOffersSharingOnceWithoutStartingSDK() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try NativeStore(directory: directory, freeLimit: 2, firstVisit: true)
        let project = ReplayProject(projectToken: "phc_test", host: "https://replay.invalid")
        let session = ReplaySession { project.configuration() }
        XCTAssertEqual(store.houses.count, 2)
        for example in store.houses { session.didCreateHouse(example.id, in: store) }
        XCTAssertFalse(session.showsFirstHousePrompt)

        let first = try store.add("首套自建房源")
        let unconfigured = ReplaySession { nil }
        unconfigured.didCreateHouse(first, in: store)
        XCTAssertFalse(unconfigured.showsFirstHousePrompt)
        session.didCreateHouse(first, in: store)
        XCTAssertTrue(session.showsFirstHousePrompt)
        XCTAssertFalse(session.enabled)
        XCTAssertFalse(session.recording)
        session.showsFirstHousePrompt = false
        session.didCreateHouse(first, in: store)
        XCTAssertFalse(session.showsFirstHousePrompt)

        try store.archive(first, archived: true)
        try store.call("remove", ["id": .string(first)])
        let restored = try NativeStore(directory: directory, freeLimit: 2)
        let nextSession = ReplaySession { project.configuration() }
        nextSession.didCreateHouse(try restored.add("再次新建"), in: restored)
        XCTAssertFalse(nextSession.showsFirstHousePrompt)
    }

    #if DEBUG
    func testReviewRequiresExplicitReplayRoute() {
        XCTAssertNil(ReviewSurface.parse(["--replay-example"]))
        XCTAssertNil(ReviewSurface.parse(["--replay-creation", UUID().uuidString]))
        XCTAssertNil(ReviewSurface.parse(["--component-review", "replay"]))
        XCTAssertEqual(ReviewSurface.parse(["--component-review", "session-replay"]), .sessionReplay)
    }
    #endif
}
