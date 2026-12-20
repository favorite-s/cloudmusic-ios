import SwiftUI
import WebKit

// MARK: - Welcome

struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var appeared = false

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 0) {
                Spacer(minLength: 20)
                Image("Logo")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 108, height: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: C.accent.opacity(0.35), radius: 28, y: 12)
                    .scaleEffect(appeared ? 1 : 0.88)
                    .opacity(appeared ? 1 : 0)
                Text("云盘音乐")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(C.text)
                    .padding(.top, 18)
                Text("天翼云盘里的私人音乐库")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(C.sub)
                    .padding(.top, 6)

                GlassCard(padding: 4, corner: 24) {
                    VStack(spacing: 0) {
                        featureRow(icon: "cloud.fill", title: "云盘直连",
                                   detail: "扫描天翼云盘根目录里的音乐，直接在线播放")
                        Divider().overlay(C.hairline).padding(.leading, 56)
                        featureRow(icon: "heart.text.square.fill", title: "歌词与收藏同步",
                                   detail: "收藏、歌词、歌词偏移、删除记录与手机 / 电脑共用一份名单")
                        Divider().overlay(C.hairline).padding(.leading, 56)
                        featureRow(icon: "arrow.down.circle.fill", title: "歌词 · 缓存 · 离线听",
                                   detail: "自动匹配歌词，边听边缓存在本机，手动下载随时离线播放")
                    }
                }
                .padding(.top, 28)
                .padding(.horizontal, 4)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 14)

                Spacer(minLength: 16)

                if !model.authNotice.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(C.amber)
                        Text(model.authNotice)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(C.text)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(C.amber.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.bottom, 10)
                }

                Button {
                    Haptic.tap()
                    model.authNotice = ""
                    model.isShowingLogin = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .font(.system(size: 17, weight: .semibold))
                        Text("登录天翼云盘")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(
                        LinearGradient(colors: [C.accent, C.accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: Capsule(style: .continuous)
                    )
                    .shadow(color: C.accent.opacity(0.4), radius: 18, y: 8)
                }
                .buttonStyle(PressScaleStyle(scale: 0.97))

                if model.hasDeviceMedia {
                    Button {
                        Haptic.tap()
                        model.enterLocalOnlyMode()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.down.circle")
                                .font(.system(size: 16, weight: .semibold))
                            Text("本地音乐 / 已下载（本机 \(model.doneDownloadCount) 首）")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundStyle(C.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(C.surface.opacity(0.92), in: Capsule(style: .continuous))
                        .overlay(Capsule(style: .continuous).stroke(C.border.opacity(0.85), lineWidth: 0.8))
                    }
                    .buttonStyle(PressScaleStyle(scale: 0.97))
                    .padding(.top, 10)
                    Text("不用登录；退出 / 换号后，下载的歌曲和本机歌词仍可看可播。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(C.dim)
                        .multilineTextAlignment(.center)
                        .padding(.top, 8)
                }

                Text("登录成功会自动进入曲库；登录态只保存在本机，不读取与音乐无关的文件。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(C.dim)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .padding(.top, 12)

                Text("v\(AppModel.appVersion) (\(AppModel.appBuild)) · iOS 自签版")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(C.dim.opacity(0.8))
                    .padding(.top, 12)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 6)
        }
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.86).delay(0.05)) {
                appeared = true
            }
        }
    }

    private func featureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(C.accent.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(C.accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(C.text)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(C.sub)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
    }
}

// MARK: - Login web view

final class LoginWebController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var isLoading = true
    @Published var isZoomed = false
    var onPageFinished: ((URL) -> Void)?

    override init() {
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: LoginFixJS.source,
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false))
        // 再在 documentEnd 注入一次：登录 iframe 若晚于父页面创建 / 动态改写，也能被适配。
        controller.addUserScript(WKUserScript(source: LoginFixJS.source,
                                              injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: false))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController = controller
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let wv = WKWebView(frame: .zero, configuration: config)
        webView = wv
        super.init()
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.customUserAgent = CloudClient.desktopUA
        wv.allowsBackForwardNavigationGestures = true
        wv.scrollView.keyboardDismissMode = .interactive
        wv.scrollView.bounces = true
        wv.scrollView.minimumZoomScale = 1.0
        wv.scrollView.maximumZoomScale = 4.0
        wv.scrollView.bouncesZoom = true
        wv.allowsLinkPreview = false
        wv.load(URLRequest(url: URL(string: "https://cloud.189.cn/web/login")!))
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        if let url = webView.url { onPageFinished?(url) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    /// 登录表单还在吗？优先找 iframe（旧版 id=udb_login，新版可能 id 变化）。
    func loginFormVisible() async -> Bool {
        let js = "(function(){var f=document.getElementById('udb_login');if(!f){var all=document.querySelectorAll('iframe');for(var i=0;i<all.length;i++){var s=all[i].getAttribute('src')||all[i].src||'';if(s.indexOf('open.e.189.cn')>=0||s.indexOf('login')>=0||s.indexOf('oauth')>=0){f=all[i];break;}}}var b=document.body;var t=(b&&b.innerText)?b.innerText:'';var w=/(?:扫码登录|账号登录)/.test(t);return !!f||w||t.length<20;})()"
        if let res = try? await webView.evaluateJavaScript(js) {
            if let b = res as? Bool { return b }
            if let n = res as? NSNumber { return n.boolValue }
        }
        return true
    }

    /// 仅用于模拟器截图排错：看登录 iframe 适配脚本有没有生效。
    func debugState() async -> String? {
        let js = "(function(){var fs=[];var all=document.querySelectorAll('iframe');for(var i=0;i<all.length;i++){var f=all[i];fs.push((f.id||'-')+'|'+String(f.getAttribute('src')||f.src||'').slice(0,64));}return JSON.stringify({p:location.pathname,zoom:window.__cmLoginZoom||0,fix:window.__cmLoginFix||0,frames:fs,iw:window.innerWidth,ih:window.innerHeight});})()"
        if let res = try? await webView.evaluateJavaScript(js) { return res as? String }
        return nil
    }

    // MARK: - Native zoom onto the login iframe (robust against page redesign)

    private static let findLoginFrameJS = "(function(){var f=document.getElementById('udb_login');if(!f){var all=document.querySelectorAll('iframe');for(var i=0;i<all.length;i++){var s=all[i].getAttribute('src')||all[i].src||'';if(s.indexOf('open.e.189.cn')>=0||s.indexOf('login')>=0||s.indexOf('oauth')>=0){f=all[i];break;}}}return f?'ok':'none';})()"

    private static let scrollLoginFrameJS = "(function(){var f=document.getElementById('udb_login');if(!f){var all=document.querySelectorAll('iframe');for(var i=0;i<all.length;i++){var s=all[i].getAttribute('src')||all[i].src||'';if(s.indexOf('open.e.189.cn')>=0||s.indexOf('login')>=0||s.indexOf('oauth')>=0){f=all[i];break;}}}if(f){f.scrollIntoView({block:'start',inline:'start'});window.scrollBy(0,-4);window.__cmLoginZoom=1;}return !!f;})()"

    /// 把登录 iframe 放大到几乎满屏：页面自身是 1200px 桌面布局，直接改 DOM 容易和站点样式打架；
    /// 用 WKWebView.pageZoom + scrollIntoView（按 iframe 左上角对齐）更稳。
    /// 登录 iframe 内部仍是 400px 布局；zoom=2.0 时可见 CSS 宽约 490px，400px 登录框可完整显示。
    @MainActor
    func focusLoginArea() async {
        guard let res = try? await webView.evaluateJavaScript(Self.findLoginFrameJS) as? String else { return }
        guard res == "ok" else { return }
        webView.pageZoom = 2.0
        isZoomed = true
        try? await Task.sleep(nanoseconds: 300_000_000)
        _ = try? await webView.evaluateJavaScript(Self.scrollLoginFrameJS)
        try? await Task.sleep(nanoseconds: 240_000_000)
        _ = try? await webView.evaluateJavaScript(Self.scrollLoginFrameJS)
    }

    @MainActor
    func resetZoom() {
        webView.pageZoom = 1.0
        isZoomed = false
        _ = webView.evaluateJavaScript("(function(){window.__cmLoginZoom=0;window.scrollTo(0,0);})()")
    }

    @MainActor
    func toggleZoom() async {
        if isZoomed {
            resetZoom()
        } else {
            await focusLoginArea()
        }
    }
}

struct LoginWebContainer: UIViewRepresentable {
    let controller: LoginWebController

    func makeUIView(context: Context) -> WKWebView { controller.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct LoginView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var controller = LoginWebController()
    @State private var isSubmitting = false
    @State private var isAutoChecking = false
    @State private var message = ""
    @State private var debugInfo = ""

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color.white.ignoresSafeArea()
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(C.accent)
                        Text("使用天翼云盘账号登录；成功后自动进入曲库。登录框会自动放大，右下角可切换；滑块验证请按住拖动。")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.black.opacity(0.62))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(hex: 0xEEF4FF))

                    if DemoSupport.isDemo, !debugInfo.isEmpty {
                        Text(debugInfo)
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(Color.black.opacity(0.58))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Color(hex: 0xFAFAFA))
                    }

                    LoginWebContainer(controller: controller)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if !message.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill")
                            Text(message)
                                .font(.system(size: 12.5, weight: .medium))
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Button("知道了") { message = "" }
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(C.danger)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color(hex: 0xFFF1F0))
                    }
                }

                if controller.isLoading {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(C.accent)
                        .frame(maxWidth: .infinity)
                }
                if isSubmitting {
                    VStack(spacing: 10) {
                        ProgressView().tint(C.accent)
                        Text("正在读取登录状态…")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.black.opacity(0.72))
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.top, 80)
                }

                // 桌面登录页很大：默认自动把登录框放大到几乎满屏，也可随时适应屏幕 / 再放大。
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            Haptic.tap()
                            Task { @MainActor in await controller.toggleZoom() }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: controller.isZoomed ? "minus.magnifyingglass" : "plus.magnifyingglass")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(controller.isZoomed ? "适应屏幕" : "放大登录框")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(Color(hex: 0x0A66D6))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.thinMaterial, in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 0.7))
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                        }
                        .buttonStyle(PressScaleStyle(scale: 0.95))
                    }
                    .padding(.trailing, 12)
                    .padding(.bottom, 14)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .allowsHitTesting(!isSubmitting)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { model.isShowingLogin = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await attemptLogin(silent: false) }
                    } label: {
                        if isSubmitting {
                            ProgressView().scaleEffect(0.8)
                        } else {
                            Text("读取登录状态").fontWeight(.semibold)
                        }
                    }
                    .disabled(isSubmitting)
                }
            }
            .navigationTitle("登录天翼云盘")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Color.white, for: .navigationBar)
            .toolbarColorScheme(.light, for: .navigationBar)
        }
        .preferredColorScheme(.light)
        .onAppear {
            controller.onPageFinished = { url in
                handlePageFinished(url)
            }
        }
        .task {
            // 登录 iframe 里的成功可能不会触发父页面跳转：轮询 Cookie + 登录表单是否消失。
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 1_800_000_000) } catch { break }
                guard model.isShowingLogin, !isSubmitting, !isAutoChecking else { continue }
                guard await SessionStore.shared.webHasLoginCookie() else { continue }
                let formVisible = await controller.loginFormVisible()
                guard !formVisible else { continue }
                await attemptLogin(silent: true)
            }
        }
    }

    private func handlePageFinished(_ url: URL) {
        guard let host = url.host, host.contains("cloud.189.cn") else { return }
        guard !url.absoluteString.contains("open.e.189.cn") else { return }
        DiagLog.log("login", "page finished host=\(host) path=\(url.path)")
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard model.isShowingLogin, !isSubmitting else { return }
            let formVisible = await controller.loginFormVisible()
            if formVisible, !controller.isZoomed {
                await controller.focusLoginArea()
            }
            if DemoSupport.isDemo {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if let s = await controller.debugState() { debugInfo = s }
            }
        }
        guard !isSubmitting, !isAutoChecking else { return }
        Task { @MainActor in
            isAutoChecking = true
            defer { isAutoChecking = false }
            let has = await SessionStore.shared.webHasLoginCookie()
            guard has else { return }
            let formVisible = await controller.loginFormVisible()
            guard !formVisible else { return }
            await attemptLogin(silent: true)
        }
    }

    private func attemptLogin(silent: Bool) async {
        guard !isSubmitting else { return }
        isSubmitting = true
        if !silent { message = "" }
        let result = await model.completeLoginFromWeb()
        isSubmitting = false
        if result.ok {
            message = ""
        } else if !silent || !result.message.contains("还没有读取到登录会话") {
            message = result.message
        }
    }
}

// MARK: - Login page layout / touch bridge (ported from Android login_fix.js)

enum LoginFixJS {
    static let source = #"""
(function () {
  window.__cmLoginFix = 1;
  var host = location.hostname;
  // 父页面（cloud.189.cn）不再重排 DOM：原生 WKWebView 放大 + scrollIntoView 登录框更稳。
  // iframe 内（open.e.189.cn）仍保留滑块 touch → mouse 桥接。
  if (host === 'open.e.189.cn') {
    fixOpenLoginFrame();
  }

  function fixCloudPage() {
    // 登录 iframe 的 id 可能变化（旧版为 udb_login）；按 src 兜底查找 open.e.189.cn / login。
    function findLoginFrame() {
      var f = document.getElementById('udb_login');
      if (f) return f;
      var frames = document.querySelectorAll('iframe');
      for (var i = 0; i < frames.length; i++) {
        var fr = frames[i];
        var src = fr.getAttribute('src') || fr.src || '';
        if (src.indexOf('open.e.189.cn') >= 0 || src.indexOf('login') >= 0 || src.indexOf('oauth') >= 0) return fr;
      }
      return null;
    }
    function ensureViewport() {
      var head = document.head || document.documentElement;
      if (!head) return;
      var m = document.querySelector('meta[name="viewport"]');
      if (!m) {
        m = document.createElement('meta');
        m.setAttribute('name', 'viewport');
        head.appendChild(m);
      }
      if (m.getAttribute('content') !== 'width=400,user-scalable=no') {
        m.setAttribute('content', 'width=400,user-scalable=no');
      }
    }
    function ensureStyle() {
      var head = document.head || document.documentElement;
      if (!head || document.getElementById('dsh-login-style')) return;
      var st = document.createElement('style');
      st.id = 'dsh-login-style';
      st.textContent = 'html,body{width:100%!important;height:100%!important;margin:0!important;padding:0!important;overflow:hidden!important;background:#fff!important;}';
      head.appendChild(st);
    }
    function ensureBackdrop() {
      if (!document.body || document.getElementById('dsh-login-backdrop')) return;
      var d = document.createElement('div');
      d.id = 'dsh-login-backdrop';
      d.style.cssText = 'position:fixed!important;left:0!important;top:0!important;right:0!important;bottom:0!important;'
          + 'width:100vw!important;height:100vh!important;margin:0!important;padding:0!important;'
          + 'background:#fff!important;z-index:2147483600!important;';
      document.body.appendChild(d);
    }
    function hasLoginUi() {
      return !!findLoginFrame();
    }
    function removeOverlay() {
      var b = document.getElementById('dsh-login-backdrop');
      if (b) b.parentNode.removeChild(b);
      var s = document.getElementById('dsh-login-style');
      if (s) s.parentNode.removeChild(s);
    }
    function fixFrame() {
      var f = findLoginFrame();
      if (!f) return false;
      var a = f.parentElement;
      while (a && a !== document.documentElement) {
        var cs = window.getComputedStyle(a);
        if (cs.transform !== 'none') a.style.setProperty('transform', 'none', 'important');
        if (cs.filter !== 'none') a.style.setProperty('filter', 'none', 'important');
        if (cs.perspective !== 'none') a.style.setProperty('perspective', 'none', 'important');
        if (cs.contain !== 'none') a.style.setProperty('contain', 'none', 'important');
        if (cs.willChange !== 'auto') a.style.setProperty('will-change', 'auto', 'important');
        if (cs.overflow !== 'visible') a.style.setProperty('overflow', 'visible', 'important');
        if (cs.zIndex !== 'auto') a.style.setProperty('z-index', 'auto', 'important');
        if (cs.opacity !== '1') a.style.setProperty('opacity', '1', 'important');
        a = a.parentElement;
      }
      var s = f.style;
      s.setProperty('position', 'fixed', 'important');
      s.setProperty('left', '50%', 'important');
      s.setProperty('top', Math.max(0, (window.innerHeight - 400) / 2) + 'px', 'important');
      s.setProperty('transform', 'translateX(-50%)', 'important');
      s.setProperty('width', '400px', 'important');
      s.setProperty('height', '400px', 'important');
      s.setProperty('margin', '0', 'important');
      s.setProperty('border', '0', 'important');
      s.setProperty('z-index', '2147483647', 'important');
      s.setProperty('visibility', 'visible', 'important');
      s.setProperty('opacity', '1', 'important');
      return true;
    }
    function apply() {
      if (!hasLoginUi()) {
        removeOverlay();
        return;
      }
      ensureViewport();
      ensureStyle();
      ensureBackdrop();
      fixFrame();
    }
    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', apply);
    } else {
      apply();
    }
    setInterval(apply, 400);
    try {
      var mo = new MutationObserver(function () { ensureViewport(); });
      mo.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['content'] });
    } catch (e) {}
  }

  function fixOpenLoginFrame() {
    var dragging = false;
    var touchId = null;
    var slider = null;
    function sliderOf(target) {
      return (target && target.closest) ? target.closest('#j__21cn_ecaptch_slider') : null;
    }
    function fireMouse(type, target, touch, buttons) {
      if (!target) target = document.body;
      var ev = new MouseEvent(type, {
        bubbles: true,
        cancelable: true,
        view: window,
        detail: 1,
        screenX: touch.screenX,
        screenY: touch.screenY,
        clientX: touch.clientX,
        clientY: touch.clientY,
        button: 0,
        buttons: buttons
      });
      target.dispatchEvent(ev);
    }
    document.addEventListener('touchstart', function (e) {
      if (e.touches && e.touches.length > 1) return;
      var sl = sliderOf(e.target);
      if (!sl) return;
      var t = e.changedTouches && e.changedTouches[0];
      if (!t) return;
      e.preventDefault();
      dragging = true;
      touchId = t.identifier;
      slider = sl;
      fireMouse('mousedown', e.target, t, 1);
    }, { capture: true, passive: false });
    document.addEventListener('touchmove', function (e) {
      if (!dragging) return;
      var t = null;
      for (var i = 0; i < e.changedTouches.length; i++) {
        if (e.changedTouches[i].identifier === touchId) {
          t = e.changedTouches[i];
          break;
        }
      }
      if (!t) return;
      e.preventDefault();
      fireMouse('mousemove', slider, t, 1);
    }, { capture: true, passive: false });
    function endTouch(e) {
      if (!dragging) return;
      var t = null;
      for (var i = 0; i < e.changedTouches.length; i++) {
        if (e.changedTouches[i].identifier === touchId) {
          t = e.changedTouches[i];
          break;
        }
      }
      if (!t) return;
      e.preventDefault();
      dragging = false;
      fireMouse('mouseup', slider, t, 0);
      touchId = null;
      slider = null;
    }
    document.addEventListener('touchend', endTouch, { capture: true, passive: false });
    document.addEventListener('touchcancel', endTouch, { capture: true, passive: false });
  }
})();
"""#
}
