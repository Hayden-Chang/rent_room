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
    @ObservationIgnored private var sdk: PostHogSDK?
    private(set) var enabled = false

    init(makeConfiguration: @escaping () -> PostHogConfig? = { NativeConfiguration.current.replay?.configuration() }) {
        self.makeConfiguration = makeConfiguration
    }

    var recording: Bool { sdk?.isSessionReplayActive() == true }

    func consent() {
        enabled = true
    }

    /// Do not begin collection until the user has consented and the indicator is visible.
    func indicatorAppeared() {
        guard enabled, sdk == nil else { return }
        guard let config = makeConfiguration() else {
            enabled = false
            return
        }
        let instance = PostHogSDK.with(config)
        sdk = instance
        instance.capture("session_replay_enabled")
    }

    func stop() {
        sdk?.stopSessionRecording()
        sdk?.close()
        sdk = nil
        enabled = false
    }
}
