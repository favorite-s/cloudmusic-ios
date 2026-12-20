import Foundation
import WebKit

/// 天翼云盘网页登录 Cookie 的抓取、持久化、恢复与清理。
@MainActor
final class SessionStore {
    static let shared = SessionStore()

    private(set) var cookies: [HTTPCookie] = []
    private let fileURL = AppPaths.session

    private struct StoredCookie: Codable {
        var name: String
        var value: String
        var domain: String
        var path: String
        var secure: Bool
        var expires: Double?
    }

    private init() {
        AppPaths.ensureDirectories()
        restore()
    }

    func restore() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([StoredCookie].self, from: data) else {
            cookies = []
            return
        }
        cookies = list.compactMap { makeCookie(from: $0) }
        for c in cookies { HTTPCookieStorage.shared.setCookie(c) }
    }

    func reloadFromDisk() {
        restore()
    }

    /// 把已保存的 Cookie 注入 WKWebsiteDataStore，重新打开登录页时保持登录态。
    func injectIntoWebView() {
        let list = cookies
        guard !list.isEmpty else { return }
        Task { @MainActor in
            let store = WKWebsiteDataStore.default().httpCookieStore
            for c in list {
                await store.setCookie(c)
            }
        }
    }

    func hasLoginCookie() -> Bool {
        for c in cookies where c.name == "COOKIE_LOGIN_USER" && c.value.count > 4 { return true }
        return false
    }

    /// 发给 `cloud.189.cn`（含 `*.cloud.189.cn`）的 Cookie 请求头。
    /// 只挑选 domain 匹配 cloud.189.cn 的 Cookie：不能把 `open.e.189.cn` 的同名 JSESSIONID
    /// 或第三方 21cn 统计 Cookie 混进去（WKWebView 的 allCookies 里都有）。
    func cookieHeader() -> String {
        let host = "cloud.189.cn"
        var byName: [String: String] = [:]
        var order: [String] = []
        for c in cookies {
            var domain = c.domain.lowercased()
            if domain.hasPrefix(".") { domain.removeFirst() }
            guard !domain.isEmpty, host == domain || host.hasSuffix("." + domain) else { continue }
            if byName[c.name] == nil { order.append(c.name) }
            byName[c.name] = c.value
        }
        return order.compactMap { name in
            guard let v = byName[name] else { return nil }
            return "\(name)=\(v)"
        }.joined(separator: "; ")
    }

    /// 只探测 WKWebView 当前是否有登录 Cookie，不落盘。
    @MainActor
    func webHasLoginCookie() async -> Bool {
        let all = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        for c in all where c.domain.contains("189.cn") {
            if c.name == "COOKIE_LOGIN_USER" && c.value.count > 4 { return true }
        }
        return false
    }

    /// 从 WKWebView 的 Cookie Store 读取 189.cn 的登录态并保存。
    @MainActor
    func captureFromWeb() async -> [HTTPCookie] {
        let all = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let relevant = all.filter { $0.domain.contains("189.cn") && !$0.value.isEmpty }
        guard !relevant.isEmpty else { return [] }
        cookies = relevant
        for c in relevant { HTTPCookieStorage.shared.setCookie(c) }
        save(relevant)
        return relevant
    }

    func save(_ list: [HTTPCookie]) {
        let stored = list.map { c in
            StoredCookie(name: c.name, value: c.value, domain: c.domain, path: c.path,
                         secure: c.isSecure, expires: c.expiresDate?.timeIntervalSince1970)
        }
        StoreIO.save(stored, to: fileURL)
    }

    /// 清除本机会话（退出登录 / 会话失效）。
    func clear() {
        cookies = []
        for c in HTTPCookieStorage.shared.cookies ?? [] where c.domain.contains("189.cn") {
            HTTPCookieStorage.shared.deleteCookie(c)
        }
        try? AppPaths.fm.removeItem(at: fileURL)
        Task { @MainActor in
            let store = WKWebsiteDataStore.default().httpCookieStore
            let all = await store.allCookies()
            for c in all where c.domain.contains("189.cn") {
                await store.deleteCookie(c)
            }
            let types = WKWebsiteDataStore.allWebsiteDataTypes()
            await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast)
        }
    }

    private func makeCookie(from stored: StoredCookie) -> HTTPCookie? {
        var props: [HTTPCookiePropertyKey: Any] = [
            .name: stored.name,
            .value: stored.value,
            .domain: stored.domain,
            .path: stored.path.isEmpty ? "/" : stored.path
        ]
        if stored.secure { props[.secure] = "TRUE" }
        if let expires = stored.expires { props[.expires] = Date(timeIntervalSince1970: expires) }
        return HTTPCookie(properties: props)
    }
}
