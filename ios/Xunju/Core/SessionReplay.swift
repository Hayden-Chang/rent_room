import Foundation
import Observation
import PostHog

struct ReplayProject: Decodable {
    let projectToken: String
    let host: String

    func configuration() -> PostHogConfig? {
        guard projectToken.wholeMatch(of: /phc_[A-Za-z0-9_-]+/) != nil,
              let url = URL(string: host), url.scheme == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }

        let config = PostHogConfig(projectToken: projectToken, host: host)
        config.personProfiles = .never
        config.setDefaultPersonProperties = false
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
        // Keep new and system-managed content covered by default. Only app-authored
        // views explicitly opt out in SessionReplayControls.
        replay.maskAllTextInputs = true
        replay.maskAllImages = true
        replay.maskAllSandboxedViews = true
        // Inline redaction hides the typed glyphs and respects the tab bar above scrolled rows.
        // The SDK falls back to the more conservative rectangular masks if Metal is unavailable.
        replay.captureMethod = .gpu
        replay.captureTouches = true
        replay.captureNetworkTelemetry = false
        replay.captureLogs = false
        return config
    }
}

/// Remember the choice across visits, but only run the SDK in the foreground.
@MainActor @Observable
final class ReplaySession {
    // The old prompt flag cannot distinguish an approval from a refusal.
    private static let promptKey = "usage-sharing.persistent-prompt-shown"
    private static let consentKey = "usage-sharing.enabled"
    private let defaults: UserDefaults
    private let makeConfiguration: () -> PostHogConfig?
    @ObservationIgnored private(set) lazy var isAvailable = makeConfiguration() != nil
    private var sdk: PostHogSDK?
    var showsLaunchPrompt = false

    init(defaults: UserDefaults = .standard,
         makeConfiguration: @escaping () -> PostHogConfig? = { NativeConfiguration.current.replay?.configuration() }) {
        self.defaults = defaults
        self.makeConfiguration = makeConfiguration
    }

    // The switch reflects consent. Remote sampling can still exclude this session.
    var enabled: Bool { sdk != nil }
    var recording: Bool { sdk?.isSessionReplayActive() == true }

    func offerSharingOnLaunch(canPresent: Bool) {
        guard canPresent, !enabled, !defaults.bool(forKey: Self.promptKey), isAvailable else { return }
        defaults.set(true, forKey: Self.promptKey)
        showsLaunchPrompt = true
    }

    func consent(isForeground: Bool) {
        guard isForeground, sdk == nil, let config = makeConfiguration() else { return }
        defaults.set(true, forKey: Self.promptKey)
        defaults.set(true, forKey: Self.consentKey)
        start(config)
    }

    func resumeIfAllowed() {
        guard sdk == nil, defaults.bool(forKey: Self.consentKey), let config = makeConfiguration() else { return }
        start(config)
    }

    private func start(_ config: PostHogConfig) {
        let instance = PostHogSDK.with(config)
        sdk = instance
        instance.capture("session_replay_enabled")
    }

    func stop() {
        defaults.set(false, forKey: Self.consentKey)
        pause()
    }

    func pause() {
        showsLaunchPrompt = false
        sdk?.stopSessionRecording()
        sdk?.close()
        sdk = nil
    }
}
