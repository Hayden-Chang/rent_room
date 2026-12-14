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
    var image: UIImage?
    var touched = false
    var preview = false

    @ObservationIgnored lazy var session = ReplaySession { [weak self] in
        guard let config = ReplayProject(projectToken: "phc_local_replay", host: "https://replay.invalid").configuration() else { return nil }
        let transport = URLSessionConfiguration.ephemeral
        transport.protocolClasses = [LocalReplayTransport.self]
        config.urlSessionConfiguration = transport
        config.setBeforeSend { [weak self] event in
            guard event.event == "$snapshot", let records = event.properties["$snapshot_data"] as? [[String: Any]] else { return nil }
            for record in records {
                guard let payload = record["data"] as? [String: Any] else { continue }
                if payload["pointerType"] as? Int == 2 {
                    Task { @MainActor [weak self] in self?.touched = true }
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

    var body: some View {
        let session = probe.session
        VStack(spacing: 0) {
            Text(english ? "Privacy" : "隐私设置")
                .font(.system(size: 17, weight: .semibold)).frame(height: 48)
            ScrollView {
                VStack(spacing: 16) {
                    SessionReplayCard(enabled: session.enabled, start: session.consent, stop: session.stop)
                    if example {
                        XJCard {
                            VStack(spacing: 12) {
                                Image("empty-art").resizable().scaledToFit().frame(height: 100)
                                Text("测试房源 · 晴天花园 302")
                                Text("模拟备注 123456")
                            }.frame(maxWidth: .infinity).postHogMask()
                        }
                        if probe.image != nil && session.enabled {
                            Button(selected ? "已选示例" : "选择示例") { selected.toggle() }
                                .buttonStyle(XJButtonStyle()).accessibilityIdentifier("replay.review.tap")
                            if probe.touched && selected {
                                Button("查看本地回放帧") { session.stop(); probe.preview = true }
                                    .accessibilityIdentifier("replay.review.preview")
                            }
                        }
                    }
                }.padding(16)
            }.background(XJTheme.background)
        }
        .modifier(ReplayPresentation(session: session))
        .environment(\.regionalLanguage, english ? .english : .chinese)
        .overlay {
            if probe.preview, let image = probe.image {
                Image(uiImage: image).resizable().ignoresSafeArea()
                    .accessibilityIdentifier("replay.review.frame")
            }
        }
    }
}
#endif
