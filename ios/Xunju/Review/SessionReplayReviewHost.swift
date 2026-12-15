#if DEBUG
import PostHog
import SwiftUI

/// Only UUID-scoped business tests and the component review use this local transport.
final class LocalReplayTransport: URLProtocol, @unchecked Sendable {
    @MainActor static func businessSession(root: URL) -> ReplaySession {
        let defaults = UserDefaults(suiteName: "ReplayBusiness.\(root.lastPathComponent)")!
        let enabled = ProcessInfo.processInfo.arguments.contains("--replay-fixture")
        return ReplaySession(defaults: defaults) {
            guard enabled, let config = configuration() else { return nil }
            config.setBeforeSend { _ in nil }
            return config
        }
    }

    static func configuration() -> PostHogConfig? {
        guard let config = ReplayProject(projectToken: "phc_local_replay", host: "https://replay.invalid").configuration() else { return nil }
        let transport = URLSessionConfiguration.ephemeral
        transport.protocolClasses = [LocalReplayTransport.self]
        config.urlSessionConfiguration = transport
        return config
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, url.host == "replay.invalid", url.lastPathComponent == "config",
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                             headerFields: ["Content-Type": "application/json"]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let config = #"{"hasFeatureFlags":false,"sessionRecording":{"endpoint":"/s/","sampleRate":1}}"#
        client?.urlProtocol(self, didLoad: Data(config.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor @Observable
private final class LocalReplayProbe {
    var image: UIImage?
    var touch: CGPoint?
    var preview = false
    var requestedAfter: Int64 = 0

    @ObservationIgnored lazy var session = ReplaySession(defaults: UserDefaults(suiteName: "ReplayReview.\(UUID())")!) { [weak self] in
        guard let config = LocalReplayTransport.configuration() else { return nil }
        config.setBeforeSend { [weak self] event in
            guard event.event == "$snapshot", let records = event.properties["$snapshot_data"] as? [[String: Any]] else { return nil }
            for record in records {
                guard let payload = record["data"] as? [String: Any] else { continue }
                if payload["pointerType"] as? Int == 2,
                   let x = payload["x"] as? Int, let y = payload["y"] as? Int {
                    Task { @MainActor [weak self] in
                        if self?.image != nil { self?.touch = CGPoint(x: x, y: y) }
                    }
                }
                guard let timestamp = record["timestamp"] as? Int64,
                      let frames = payload["wireframes"] as? [[String: Any]],
                      let encoded = frames.first?["base64"] as? String,
                      let body = encoded.split(separator: ",").last, let data = Data(base64Encoded: String(body)) else { continue }
                Task { @MainActor [weak self] in
                    guard let self, image == nil, timestamp >= requestedAfter else { return }
                    image = UIImage(data: data)
                }
            }
            return nil // Drop every event before queueing, including the actual masked snapshots.
        }
        return config
    }
}

struct SessionReplayReviewHost: View {
    @State private var probe = LocalReplayProbe()
    @State private var selected = false
    @State private var query = ""
    @State private var tab = "清单"
    @State private var coordinator = MPSwipeCoordinator()
    private let english = ProcessInfo.processInfo.arguments.contains("--replay-english")
    private let example = ProcessInfo.processInfo.arguments.contains("--replay-example")

    var body: some View {
        Group {
            if ProcessInfo.processInfo.arguments.contains("--replay-checklist"), probe.session.enabled {
                checklist
            } else {
                settings(probe.session)
            }
        }
        .modifier(ReplayLifecycle(session: probe.session))
        .environment(\.regionalLanguage, english ? .english : .chinese)
        .onAppear { AppLanguage.shared.value = english ? .english : .chinese }
    }

    // Use the real scroll container and tab bar. Some private rows extend below the viewport.
    private var checklist: some View {
        ZStack {
            MPRetainedPage(active: tab == "清单") {
                MPChecklistSurface(done: 1, total: 16, issues: 0, phase: .constant("全部"),
                                   query: $query, filters: .constant([]), showFilters: .constant(false),
                                   coordinator: coordinator, capture: {}) {
                    VStack(spacing: 0) {
                        ForEach(0..<16) { index in
                            MPFieldRow(item: MPFieldItem(id: "sample\(index)", title: "楼层", kind: .number),
                                       state: .constant(MPFieldState(text: "1234")),
                                       coordinator: coordinator, note: {}, capture: {})
                        }
                    }
                }
            }
            if tab == "总结" {
                SummaryInput(decision: .constant(""), note: .constant("模拟备注")).padding()
            }
        }
        .background(XJTheme.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            XJTabBar(selection: $tab, items: [("清单", "checklist"), ("影像", "media"), ("问题", "issues"), ("总结", "summary")])
        }
        .safeAreaInset(edge: .top) {
            Button(probe.preview ? "查看回放" : "查看下一帧") {
                probe.requestedAfter = Int64(Date().timeIntervalSince1970 * 1000)
                probe.image = nil
                probe.preview = true
            }.accessibilityIdentifier("replay.checklist.next")
        }
        .toolbar {
            ToolbarItem(placement: .keyboard) {
                Button("完成") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }.accessibilityIdentifier("replay.checklist.done")
            }
        }
        .overlay {
            if probe.preview, let image = probe.image {
                Image(uiImage: image).resizable().ignoresSafeArea()
                    .accessibilityIdentifier("replay.checklist.frame")
                    .onTapGesture { probe.preview = false }
            }
        }
    }

    private func settings(_ session: ReplaySession) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                XJCard(verticalPadding: 4) {
                    SessionReplaySettingsRow(session: session)
                }
                if example {
                    XJCard {
                        VStack(spacing: 12) {
                            HStack {
                                Image(systemName: "house.fill").foregroundStyle(.cyan).replayPublic()
                                AppText("我的房源").foregroundStyle(.orange).replayPublic()
                            }.font(.title.bold())
                            VStack {
                                Image("empty-art").resizable().scaledToFit().frame(height: 84)
                                Text("测试房源 · 晴天花园 302")
                                Text("模拟备注 123456").foregroundStyle(.purple)
                            }.replayPrivate()
                            MPFieldRow(item: MPFieldItem(id: "window", title: "窗户密封", options: ["是", "否"]),
                                       state: .constant(MPFieldState(note: "模拟备注 456789")),
                                       coordinator: MPSwipeCoordinator(), note: {}, capture: {})
                            MPFieldRow(item: MPFieldItem(id: "cost_custom", title: "模拟私人费用", kind: .number),
                                       state: .constant(MPFieldState(text: "1234")),
                                       coordinator: MPSwipeCoordinator(), note: {}, capture: {})
                        }.frame(maxWidth: .infinity)
                    }
                    if session.enabled {
                        // Keep the target in the first frame. Only enable it after the SDK is ready.
                        let ready = probe.image != nil && session.recording
                        Button(selected ? "已选示例" : "选择示例") { selected.toggle() }
                            .buttonStyle(XJButtonStyle()).disabled(!ready)
                            .accessibilityIdentifier(ready ? "replay.review.tap" : "replay.review.waiting")
                        if let touch = probe.touch, selected {
                            Button("查看本地回放帧") { session.stop(); probe.preview = true }
                                .accessibilityIdentifier("replay.review.preview")
                                .accessibilityValue("\(Int(touch.x)),\(Int(touch.y))")
                        }
                    }
                }
            }.padding(16)
        }
        .background(XJTheme.background)
        .miniNavigation(AppCopy.text("我的", language: english ? .english : .chinese), showsBack: false)
        .overlay {
            if probe.preview, let image = probe.image {
                Image(uiImage: image).resizable().ignoresSafeArea()
                    .accessibilityIdentifier("replay.review.frame")
            }
        }
    }
}
#endif
