import SwiftUI
import WebKit

struct LoginScreen: View {
    var onFinish: ([String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isReading = false

    var body: some View {
        NavigationStack {
            LoginWebView()
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("登录天翼云盘")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("读取会话") { readCookies() }
                    }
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

    private func readCookies() {
        isReading = true
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let names = cookies.map(\.name)
            DispatchQueue.main.async {
                isReading = false
                onFinish(names)
                dismiss()
            }
        }
    }
}

struct LoginWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        if let url = URL(string: "https://cloud.189.cn/web/main/") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
