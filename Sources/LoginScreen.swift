import SwiftUI
import WebKit

struct LoginScreen: View {
    var onFinish: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isReading = false
    @State private var message = ""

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
                .overlay(alignment: .bottom) {
                    if !message.isEmpty {
                        Text(message)
                            .font(.footnote)
                            .padding(10)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
                            .padding(.bottom, 20)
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
        message = ""
        Task { @MainActor in
            let ok = await SessionStore.shared.capture()
            isReading = false
            if ok {
                onFinish(true)
                dismiss()
            } else {
                message = "没有抓到会话，请先完成登录再点读取"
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
