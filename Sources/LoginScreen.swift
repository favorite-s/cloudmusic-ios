import SwiftUI
import WebKit

struct LoginScreen: View {
    var onFinish: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isReading = false
    @State private var autoTried = false
    @State private var message = "请登录。登录成功跳到文件列表后会自动读取会话。"

    var body: some View {
        NavigationStack {
            LoginWebView(onPageFinished: handlePage)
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
                    Text(message)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .padding(10)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .padding(.bottom, 20)
                        .padding(.horizontal, 16)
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
        guard url.host == "cloud.189.cn", !url.path.contains("login") else { return }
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
    var onPageFinished: (URL) -> Void

    private static let desktopUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

    func makeCoordinator() -> Coordinator {
        Coordinator(onPageFinished: onPageFinished)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.customUserAgent = Self.desktopUserAgent
        if let url = URL(string: "https://cloud.189.cn/web/main/") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let onPageFinished: (URL) -> Void

        init(onPageFinished: @escaping (URL) -> Void) {
            self.onPageFinished = onPageFinished
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let url = webView.url {
                onPageFinished(url)
            }
        }
    }
}
