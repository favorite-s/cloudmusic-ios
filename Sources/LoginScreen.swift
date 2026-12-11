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
    @State private var message = "已适配屏幕宽度。建议勾选「30天内自动登录」，用账号密码或短信登录。"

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

    private static let viewportScript = """
    (function () {
      function apply() {
        try {
          var head = document.head || document.documentElement;
          if (!head) { return; }
          var meta = document.querySelector('meta[name="viewport"]');
          if (!meta) {
            meta = document.createElement('meta');
            meta.setAttribute('name', 'viewport');
            head.appendChild(meta);
          }
          meta.setAttribute('content', 'width=1200, user-scalable=yes, maximum-scale=5.0');
        } catch (e) { }
      }
      apply();
      document.addEventListener('DOMContentLoaded', apply);
      window.addEventListener('load', apply);
      setTimeout(apply, 600);
      setTimeout(apply, 1500);
      setTimeout(apply, 3000);
    })();
    """

    func makeCoordinator() -> Coordinator {
        Coordinator(onPageFinished: onPageFinished)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.viewportScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.viewportScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        )
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.customUserAgent = Self.desktopUserAgent
        webView.scrollView.maximumZoomScale = 3
        webView.scrollView.bounces = true
        if let url = URL(string: "https://cloud.189.cn/web/main/") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let target: CGFloat = zoom.zoomedIn ? 2.2 : 1.0
        if abs(uiView.scrollView.zoomScale - target) > 0.1 {
            uiView.scrollView.setZoomScale(target, animated: true)
        }
    }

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
