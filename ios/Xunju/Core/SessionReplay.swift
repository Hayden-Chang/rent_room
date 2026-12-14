import Foundation
import Observation
import PostHog

struct ReplayProject: Decodable {
    let projectToken: String
    let host: String

    func configuration() -> PostHogConfig? {
        guard projectToken.hasPrefix("phc_"), projectToken.count > 4,
              let url = URL(string: host), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }

        let config = PostHogConfig(projectToken: projectToken, host: host)
        config.personProfiles = .never
        config.disableGeoIp = true
        config.surveys = false
        config.preloadFeatureFlags = false
        config.sendFeatureFlagEvent = false
        config.captureApplicationLifecycleEvents = false
        config.captureScreenViews = false
        config.captureElementInteractions = false
        config.captureSwiftUIElementInteractions = false
        config.captureAutocaptureElementText = false
        config.capturePushNotificationOpened = false
        config.capturePushNotificationSubscriptions = false
        config.rageClickConfig.enabled = false

        config.sessionReplay = true
        let replay = config.sessionReplayConfig
        replay.maskAllTextInputs = true
        replay.maskAllImages = true
        replay.maskAllSandboxedViews = true
        replay.captureTouches = true
        replay.captureNetworkTelemetry = false
        replay.captureLogs = false
        return config
    }
}

/// Consent lasts for one foreground visit. No SDK or on-disk consent on launch.
@MainActor @Observable
final class ReplaySession {
    private let makeConfiguration: () -> PostHogConfig?
    private var sdk: PostHogSDK?
    private var offeredSharing = false
    var showsFirstHousePrompt = false

    init(makeConfiguration: @escaping () -> PostHogConfig? = { NativeConfiguration.current.replay?.configuration() }) {
        self.makeConfiguration = makeConfiguration
    }

    // The switch reflects consent. Remote sampling can still exclude this session.
    var enabled: Bool { sdk != nil }
    var recording: Bool { sdk?.isSessionReplayActive() == true }

    // Only call with the ID returned by a successful add. The persisted first
    // ID excludes seeded examples and survives archiving or deleting a house.
    func didCreateHouse(_ id: String, in store: NativeStore) {
        guard !offeredSharing, !id.isEmpty, id == store.state["xiaoda"]["firstHouseId"].string,
              store.activeHouses.contains(where: { $0.id == id }),
              makeConfiguration() != nil else { return }
        offeredSharing = true
        showsFirstHousePrompt = true
    }

    func consent(isForeground: Bool) {
        guard isForeground, sdk == nil, let config = makeConfiguration() else { return }
        offeredSharing = true
        let instance = PostHogSDK.with(config)
        sdk = instance
        instance.capture("session_replay_enabled")
    }

    func stop() {
        sdk?.stopSessionRecording()
        sdk?.close()
        sdk = nil
    }
}
