import SwiftUI

struct ReplayPresentation: ViewModifier {
    let session: ReplaySession
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if session.enabled {
                SessionReplayIndicator(stop: session.stop)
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

/// The card never starts recording until the consent sheet has left the screen.
struct SessionReplayCard: View {
    let enabled: Bool
    let start: () -> Void
    let stop: () -> Void
    @Environment(\.regionalLanguage) private var language
    @State private var explaining = false
    @State private var accepted = false

    var body: some View {
        XJCard(verticalPadding: 14) {
            HStack(spacing: 12) {
                Image(systemName: "play.rectangle.on.rectangle")
                    .font(.system(size: 18, weight: .medium)).foregroundStyle(XJTheme.primary)
                    .frame(width: 38, height: 38).background(XJTheme.soft, in: RoundedRectangle(cornerRadius: 11))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(language == .english ? "Session replay" : "会话回放")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(XJTheme.ink)
                    Text(enabled
                         ? (language == .english ? "Stops when you leave the app" : "切到后台后自动停止")
                         : (language == .english ? "Help us improve RentVisit" : "帮助我们改进看房体验"))
                        .font(.system(size: 13)).foregroundStyle(XJTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button {
                    if enabled { stop() } else { explaining = true }
                } label: {
                    Text(enabled ? (language == .english ? "Stop" : "停止") : (language == .english ? "Enable" : "开启"))
                        .font(.system(size: 14, weight: .semibold)).fixedSize()
                        .foregroundStyle(enabled ? XJTheme.danger : XJTheme.primary)
                        .padding(.horizontal, 16).frame(minHeight: 34)
                        .background(enabled ? XJTheme.dangerBackground : XJTheme.soft, in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier(enabled ? "replay.stop" : "replay.request")
            }
        }
        .sheet(isPresented: $explaining, onDismiss: {
            guard accepted else { return }
            accepted = false
            start()
        }) {
            ReplayConsentSheet { choice in
                accepted = choice
                explaining = false
            }
        }
    }
}

private struct ReplayConsentSheet: View {
    let choose: (Bool) -> Void
    @Environment(\.regionalLanguage) private var language
    private var english: Bool { language == .english }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(english ? "Share this session?" : "分享本次操作回放？")
                    .font(.system(size: 22, weight: .bold)).foregroundStyle(XJTheme.ink)
                    .accessibilityAddTraits(.isHeader)
                detail("rectangle.and.hand.point.up.left", english ? "What we record" : "记录哪些内容",
                       english ? "PostHog receives in-app screenshots, taps and an anonymous ID to help us find usability issues." :
                        "应用内的界面截图、触摸位置和匿名标识会发送至 PostHog，帮助我们发现操作中遇到的问题。")
                detail("eye.slash", english ? "What stays private" : "如何保护隐私",
                       english ? "We mask text and images. We don’t record audio, network requests or console logs." :
                        "回放会遮挡文字和图片，不录制声音，也不采集网络请求和控制台日志。")
                detail("stop.circle", english ? "You’re in control" : "随时可以停止",
                       english ? "Tap Stop at the top or leave the app to stop. Declining won’t affect any features." :
                        "点击顶部的「停止」或将应用切到后台即可结束。不开启也能正常使用所有功能。")
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.top, 32)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Button(english ? "Agree and enable" : "同意并开启") { choose(true) }
                    .buttonStyle(XJButtonStyle(primary: true)).accessibilityIdentifier("replay.agree")
                Button(english ? "Not now" : "暂不开启") { choose(false) }
                    .buttonStyle(XJButtonStyle()).accessibilityIdentifier("replay.decline")
            }.padding(.horizontal, 24).padding(.vertical, 12).background(.white)
        }
        .presentationDetents([.height(english ? 530 : 470), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.white)
    }

    private func detail(_ icon: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(XJTheme.primary)
                .frame(width: 22, height: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(XJTheme.ink)
                Text(body).font(.system(size: 14)).lineSpacing(3).foregroundStyle(XJTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Kept outside the scrolling content so stop remains accessible.
struct SessionReplayIndicator: View {
    let stop: () -> Void
    @Environment(\.regionalLanguage) private var language

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(XJTheme.danger).frame(width: 8, height: 8)
            Text(language == .english ? "Session replay on" : "会话回放已开启")
                .accessibilityIdentifier("replay.indicator")
            Spacer()
            Button(language == .english ? "Stop" : "停止", action: stop)
                .frame(minWidth: 44, minHeight: 44).buttonStyle(.plain)
                .accessibilityIdentifier("replay.indicator.stop")
        }
        .font(.system(size: 14, weight: .semibold)).foregroundStyle(XJTheme.danger)
        .padding(.horizontal, 18).background(XJTheme.dangerBackground)
    }
}
