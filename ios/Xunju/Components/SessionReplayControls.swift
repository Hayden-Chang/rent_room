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
