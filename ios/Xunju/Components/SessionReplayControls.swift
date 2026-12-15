import PostHog
import SwiftUI

extension View {
    /// Only for app-authored labels and artwork. Never opt out a screen, form or
    /// button that also contains user text, pictures, or imported values.
    func replayPublic() -> some View {
        // Keep the SDK's sublayer observer local when SwiftUI replaces a long list.
        postHogNoMask().compositingGroup()
    }

    func replayPrivate() -> some View { postHogMask() }

    /// Reused display slots can contain either built-in copy or private content.
    /// Decide by the data source, never by matching the displayed string.
    @ViewBuilder func replayPublic(when isPublic: Bool) -> some View {
        if isPublic { replayPublic() } else { replayPrivate() }
    }
}

struct SessionReplaySettingsRow: View {
    let session: ReplaySession
    @Environment(\.regionalLanguage) private var language
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let english = language == .english
        let title = english ? "Share usage data" : "分享使用数据"
        let hint = english
            ? "Share masked screenshots, taps and an anonymous ID with PostHog for session replay. Sharing resumes when you return until you turn it off."
            : "向 PostHog 分享脱敏截图、触摸位置和匿名标识，用于会话回放。返回前台自动恢复，可随时关闭。"
        Toggle(title, isOn: Binding(
            get: { session.enabled },
            set: { value in
                if value { session.consent(isForeground: phase == .active) } else { session.stop() }
            }
        ))
        .font(.system(size: 14, weight: .medium))
        .toggleStyle(MPSwitchStyle())
        .frame(minHeight: 50)
        .accessibilityHint(hint)
        .accessibilityIdentifier("settings.replay")
    }
}

struct ReplayLaunchPrompt: ViewModifier {
    @Bindable var session: ReplaySession
    let ready: Bool
    @Environment(\.regionalLanguage) private var language
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        let english = language == .english
        content.onChange(of: ready && phase == .active, initial: true) { _, canPresent in
            session.offerSharingOnLaunch(canPresent: canPresent)
        }
        .alert(english ? "Allow sharing usage data?" : "允许分享使用数据吗？",
               isPresented: $session.showsLaunchPrompt) {
            Button(english ? "Don’t Allow" : "不允许", role: .cancel) {}
            Button(english ? "Allow" : "允许") { session.consent(isForeground: phase == .active) }
        } message: {
            Text(english
                 ? "We send screenshots with private content masked, touch locations and an anonymous ID to PostHog for session replay. Sharing resumes each time you open the app until you turn it off in Settings."
                 : "共享其他非个人数据以改进应用。随时在“设置”中将其关闭。")
        }
    }
}

struct ReplayLifecycle: ViewModifier {
    let session: ReplaySession
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        // A full-screen form can hide the current view without leaving the app.
        content.onChange(of: phase, initial: true) { _, phase in
            if phase == .background { session.pause() }
            if phase == .active { session.resumeIfAllowed() }
        }
    }
}
