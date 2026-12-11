import Foundation
import WebKit
import Combine

final class SessionStore: ObservableObject {
    static let shared = SessionStore()

    @Published var hasSession = false
    @Published var lastError = ""

    private(set) var cookies: [HTTPCookie] = []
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
        cookies = list.compactMap { makeCookie(from: $0) }
        for cookie in cookies {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
        hasSession = !cookies.isEmpty
    }

    func cookieHeader() -> String {
        cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    @MainActor
    func capture() async -> Bool {
        let all = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let relevant = all.filter { $0.domain.contains("189.cn") }
        guard !relevant.isEmpty else {
            lastError = "没有读取到天翼云盘的会话"
            return false
        }
        clearOldCookies()
        cookies = relevant
        for cookie in relevant {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
        save(relevant)
        do {
            _ = try await Cloud189API.shared.listFolder(folderId: "-11", pageNum: 1)
            hasSession = true
            lastError = ""
            return true
        } catch {
            hasSession = false
            lastError = "登录会话无效：\(error.localizedDescription)"
            return false
        }
    }

    func clear() {
        hasSession = false
        cookies = []
        clearOldCookies()
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func clearOldCookies() {
        if let all = HTTPCookieStorage.shared.cookies {
            for cookie in all where cookie.domain.contains("189.cn") {
                HTTPCookieStorage.shared.deleteCookie(cookie)
            }
        }
    }

    private func save(_ list: [HTTPCookie]) {
        let stored = list.map { cookie in
            StoredCookie(
                name: cookie.name,
                value: cookie.value,
                domain: cookie.domain,
                path: cookie.path,
                secure: cookie.isSecure,
                expires: cookie.expiresDate?.timeIntervalSince1970
            )
        }
        if let data = try? JSONEncoder().encode(stored) {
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
