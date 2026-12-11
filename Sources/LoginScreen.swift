import SwiftUI
import WebKit

final class ZoomState: ObservableObject {
    @Published var zoomedIn = false
}

struct LoginScreen: View {
    var onFinish: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isReading = false
    @State private var autoTried = false
    @StateObject private var zoom = ZoomState()
    @State private var message = "账号密码 / 短信 / 二维码都在。码小点「放大」，用另一台设备扫。"

    var body: some View {
        NavigationStack {
            LoginWebView(zoom: zoom, onPageFinished: handlePage)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("登录天翼云盘")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("读取会话") { readCookies(silent: false) }
                    }
                }
                .overlay(alignment: .bottom) {
                    HStack(spacing: 12) {
                        Text(message)
                            .font(.footnote)
                            .multilineTextAlignment(.leading)
                        Button(zoom.zoomedIn ? "适应" : "放大") {
                            zoom.zoomedIn.toggle()
                        }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal, 14)
                    .padding(.bottom, 20)
                }
                .overlay {
                    if isReading {
                        ProgressView()
                            .padding(12)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
        }
    }

    private func handlePage(_ url: URL) {
        guard !autoTried else { return }
        let host = url.host ?? ""
        guard host.contains("189.cn") else { return }
        guard !url.path.contains("login") else { return }
        guard url.path.contains("main") else { return }
        autoTried = true
        readCookies(silent: true)
    }

    private func readCookies(silent: Bool) {
        guard !isReading else { return }
        isReading = true
        if !silent {
            message = "正在读取会话…"
        }
        Task { @MainActor in
            let ok = await SessionStore.shared.capture()
            isReading = false
            if ok {
                onFinish(true)
                dismiss()
            } else {
                autoTried = false
                if !silent {
                    message = "读取失败：请确认已登录并看到文件列表后再点一次"
                }
            }
        }
    }
}

struct LoginWebView: UIViewRepresentable {
    @ObservedObject var zoom: ZoomState
    var onPageFinished: (URL) -> Void

    private static let desktopUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

    static func targetZoom(width: CGFloat, zoomedIn: Bool) -> CGFloat {
        guard width > 10 else { return 1.0 }
        let fit = max(0.25, min(1.0, width / 1280.0))
        return zoomedIn ? 1.0 : fit
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(zoom: zoom, onPageFinished: onPageFinished)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.customUserAgent = Self.desktopUserAgent
        webView.scrollView.maximumZoomScale = 3
        webView.scrollView.minimumZoomScale = 0.25
        if let url = URL(string: "https://cloud.189.cn/web/main/") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let target = Self.targetZoom(width: uiView.bounds.width, zoomedIn: zoom.zoomedIn)
        if abs(uiView.pageZoom - target) > 0.01 {
            uiView.pageZoom = target
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let zoom: ZoomState
        private let onPageFinished: (URL) -> Void

        init(zoom: ZoomState, onPageFinished: @escaping (URL) -> Void) {
            self.zoom = zoom
            self.onPageFinished = onPageFinished
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let target = LoginWebView.targetZoom(width: webView.bounds.width, zoomedIn: zoom.zoomedIn)
            if abs(webView.pageZoom - target) > 0.01 {
                webView.pageZoom = target
            }
            if let url = webView.url {
                onPageFinished(url)
            }
        }
    }
}
