import SwiftUI

struct SessionReplaySettingsRow: View {
    let session: ReplaySession
    @Environment(\.regionalLanguage) private var language
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let english = language == .english
        let title = english ? "Share usage data" : "分享使用数据"
        let detail = english
            ? "Share masked screenshots, taps and an anonymous ID with PostHog for session replay. Sharing stops in the background."
            : "向 PostHog 分享脱敏截图、触摸位置和匿名标识，用于回放本次操作。切到后台即停止。"
        Toggle(isOn: Binding(
            get: { session.enabled },
            set: { value in
                if value { session.consent(isForeground: phase == .active) } else { session.stop() }
            }
        )) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(detail).font(.caption).foregroundStyle(XJTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 8)
        }
        .toggleStyle(MPSwitchStyle())
        .frame(minHeight: 50)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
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
                 ? "We send screenshots with text and images masked, touch locations and an anonymous ID to PostHog to replay this session and improve the app. Sharing stops when you leave the app."
                 : "应用会向 PostHog 发送遮挡文字和图片后的截图、触摸位置及匿名标识，用于回放本次操作、改进体验。切到后台即停止。")
        }
    }
}

struct ReplayLifecycle: ViewModifier {
    let session: ReplaySession
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .onChange(of: phase) { _, phase in
                if phase == .background { session.stop() }
            }
            .onDisappear(perform: session.stop)
    }
}
