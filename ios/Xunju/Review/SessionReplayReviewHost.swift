#if DEBUG
import PostHog
import SwiftUI

/// The isolated review never uses the app's configuration or sends events.
private final class LocalReplayTransport: URLProtocol, @unchecked Sendable {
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
    let reviewID: UUID
    var image: UIImage?
    var touch: CGPoint?
    var preview = false

    init() {
        let args = ProcessInfo.processInfo.arguments
        reviewID = args.firstIndex(of: "--replay-launch").flatMap { index in
            args.indices.contains(index + 1) ? UUID(uuidString: args[index + 1]) : nil
        } ?? UUID()
    }

    @ObservationIgnored lazy var session = ReplaySession(defaults: UserDefaults(suiteName: "ReplayReview.\(reviewID)")!) { [weak self] in
        guard let config = ReplayProject(projectToken: "phc_local_replay", host: "https://replay.invalid").configuration() else { return nil }
        let transport = URLSessionConfiguration.ephemeral
        transport.protocolClasses = [LocalReplayTransport.self]
        config.urlSessionConfiguration = transport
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
                guard let frames = payload["wireframes"] as? [[String: Any]],
                      let encoded = frames.first?["base64"] as? String,
                      let body = encoded.split(separator: ",").last, let data = Data(base64Encoded: String(body)) else { continue }
                Task { @MainActor [weak self] in
                    if self?.image == nil { self?.image = UIImage(data: data) }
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
    private let english = ProcessInfo.processInfo.arguments.contains("--replay-english")
    private let example = ProcessInfo.processInfo.arguments.contains("--replay-example")
    private let launch = ProcessInfo.processInfo.arguments.contains("--replay-launch")

    var body: some View {
        let session = probe.session
        Group {
            if launch {
                ReplayLaunchReview(session: session, reviewID: probe.reviewID)
            } else {
                settings(session)
            }
        }
        .modifier(ReplayLifecycle(session: session))
        .environment(\.regionalLanguage, english ? .english : .chinese)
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
                            Image("empty-art").resizable().scaledToFit().frame(height: 100)
                            Text("测试房源 · 晴天花园 302")
                            Text("模拟备注 123456")
                        }.frame(maxWidth: .infinity).postHogMask()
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

/// Use the onboarding and home components with disposable records, including across relaunches.
private struct ReplayLaunchReview: View {
    let session: ReplaySession
    let reviewID: UUID
    @Environment(\.regionalLanguage) private var language
    @State private var store: NativeStore?
    @State private var draft = InspectionTemplateDraft(order: [])
    @State private var mode = InspectionMode.simple
    @State private var tab = "房源"
    @State private var adding = false
    @State private var error = ""

    var body: some View {
        Group {
            if !error.isEmpty { Text(error) }
            else if let store {
                if store.state["xiaoda"]["setup"].string != "done" {
                    InspectionSetupSurface(draft: $draft, mode: $mode, conciseWelcome: true) {
                        do { try store.call("setupFinish", ["value": .string(mode.rawValue)]) }
                        catch { self.error = error.localizedDescription }
                    }.miniNavigation(AppCopy.text("初次见面"), showsBack: false, background: .white)
                } else if tab == "房源" {
                    MPHomeSurface(houses: store.activeHouses.map { MPHouseItem(id: $0.id, card: $0.card) },
                                  add: { adding = true }, open: { _ in }, manage: { _ in })
                        .miniNavigation(AppCopy.text("我的房源"), showsBack: false)
                        .fullScreenCover(isPresented: $adding) {
                            NavigationStack {
                                NewHouseSurface(name: AppCopy.text("第\(store.nextHouseNumber)套")) { name in
                                    try store.add(name)
                                }
                            }
                        }
                } else {
                    ScrollView {
                        XJCard(verticalPadding: 4) { SessionReplaySettingsRow(session: session) }.padding(16)
                    }.miniNavigation(AppCopy.text("我的"), showsBack: false)
                }
            } else { ProgressView() }
        }
        .background(XJTheme.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let store, store.state["xiaoda"]["setup"].string == "done" {
                XJTabBar(selection: $tab, items: [("房源", "home"), ("我的", "settings")])
            }
        }
        .modifier(ReplayLaunchPrompt(session: session, ready: store != nil && error.isEmpty))
        .task {
            guard store == nil else { return }
            AppLanguage.shared.value = language
            let directory = FileManager.default.temporaryDirectory.appending(path: "ReplayReview/\(reviewID)")
            do {
                let value = try NativeStore(directory: directory)
                draft = InspectionTemplateDraft(try value.call("setupState")["config"])
                store = value
            } catch { self.error = error.localizedDescription }
        }
    }
}
#endif
