import SwiftUI

struct SessionReplaySettingsRow: View {
    let session: ReplaySession
    @Environment(\.regionalLanguage) private var language
    @Environment(\.scenePhase) private var phase
    @State private var requestingConsent = false

    var body: some View {
        let english = language == .english
        Toggle(english ? "Share session replay" : "分享操作回放", isOn: Binding(
            get: { session.enabled },
            set: { value in
                if value { requestingConsent = true } else { session.stop() }
            }
        ))
        .font(.system(size: 14, weight: .medium))
        .toggleStyle(MPSwitchStyle())
        .frame(minHeight: 50)
        .accessibilityIdentifier("settings.replay")
        .alert(english ? "Allow sharing this session?" : "允许分享本次操作回放吗？", isPresented: $requestingConsent) {
            Button(english ? "Don’t Allow" : "不允许", role: .cancel) {}
            Button(english ? "Allow" : "允许") { session.consent(isForeground: phase == .active) }
        } message: {
            Text(english
                 ? "If you allow, PostHog will receive screenshots with text and images masked, taps and an anonymous ID to help improve the app. Sharing stops when you leave the app."
                 : "点「允许」后，应用会向 PostHog 发送遮挡文字和图片后的截图、触摸位置及匿名标识，用于改进体验。切到后台即停止。")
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
