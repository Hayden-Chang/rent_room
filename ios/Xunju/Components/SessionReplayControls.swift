import SwiftUI

struct SessionReplaySettingsRow: View {
    let session: ReplaySession
    @Environment(\.regionalLanguage) private var language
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
            Button(english ? "Allow" : "允许", action: session.consent)
        } message: {
            Text(english
                 ? "To improve the app, we share screenshots with text and images masked, taps and an anonymous ID with PostHog. Recording stops when you leave the app."
                 : "为改进体验，我们会向 PostHog 发送遮挡文字和图片后的截图、触摸位置和匿名标识。切到后台即停止。")
        }
    }
}

struct ReplayPresentation: ViewModifier {
    let session: ReplaySession
    @Environment(\.scenePhase) private var phase
    @Environment(\.regionalLanguage) private var language

    func body(content: Content) -> some View {
        content.overlay(alignment: .topTrailing) {
            if session.enabled {
                Text(language == .english ? "REC" : "录制中")
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityIdentifier("replay.indicator")
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) { Circle().frame(width: 6, height: 6) }
                    .foregroundStyle(XJTheme.danger)
                    .frame(height: 44).padding(.trailing, 14)
                    .allowsHitTesting(false)
                    .onAppear {
                        if phase == .active { session.indicatorAppeared() } else { session.stop() }
                    }
                    .onDisappear(perform: session.stop)
            }
        }
        .onChange(of: phase) { _, phase in
            if phase == .background { session.stop() }
        }
    }
}
