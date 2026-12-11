import Foundation
import WebKit
import Combine

final class SessionStore: ObservableObject {
    static let shared = SessionStore()

    @Published var hasSession = false
    @Published var lastError = ""

    private let fileURL: URL

    private struct StoredCookie: Codable {
        var name: String
        var value: String
        var domain: String
        var path: String
        var secure: Bool
        var expires: Double?
    }

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true, attributes: nil)
        fileURL = support.appendingPathComponent("session.json")
        restore()
    }

    func restore() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([StoredCookie].self, from: data),
              !list.isEmpty else {
            hasSession = false
            return
        }
        for stored in list {
            if let cookie = makeCookie(from: stored) {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
        }
        hasSession = true
    }

    @MainActor
    func capture() async -> Bool {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let relevant = cookies.filter { $0.domain.contains("189.cn") }
        guard !relevant.isEmpty else {
            lastError = "没有读取到天翼云盘的会话"
            return false
        }
        clearOldCookies()
        for cookie in relevant {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
        save(relevant)
        hasSession = true
        lastError = ""
        return true
    }

    func clear() {
        hasSession = false
        clearOldCookies()
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func clearOldCookies() {
        if let cookies = HTTPCookieStorage.shared.cookies {
            for cookie in cookies where cookie.domain.contains("189.cn") {
                HTTPCookieStorage.shared.deleteCookie(cookie)
            }
        }
    }

    private func save(_ cookies: [HTTPCookie]) {
        let list = cookies.map { cookie in
            StoredCookie(
                name: cookie.name,
                value: cookie.value,
                domain: cookie.domain,
                path: cookie.path,
                secure: cookie.isSecure,
                expires: cookie.expiresDate?.timeIntervalSince1970
            )
        }
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func makeCookie(from stored: StoredCookie) -> HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: stored.name,
            .value: stored.value,
            .domain: stored.domain,
            .path: stored.path.isEmpty ? "/" : stored.path
        ]
        if stored.secure {
            properties[.secure] = "TRUE"
        }
        if let expires = stored.expires {
            properties[.expires] = Date(timeIntervalSince1970: expires)
        }
        return HTTPCookie(properties: properties)
    }
}
