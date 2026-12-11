import Foundation
import WebKit

enum Probe {
    static func run() async -> String {
        var payload: [String: Any] = [:]

        let wkAll = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let wk = wkAll.filter { $0.domain.contains("189.cn") }
        payload["wkCount"] = wk.count
        payload["wk"] = wk.map { cookie in
            ["name": cookie.name, "domain": cookie.domain, "path": cookie.path]
        }

        let stored = SessionStore.shared.cookies
        payload["storedCount"] = stored.count
        payload["stored"] = stored.map { cookie in
            ["name": cookie.name, "domain": cookie.domain, "path": cookie.path]
        }
        payload["missingInStore"] = wk.filter { wkCookie in
            !stored.contains(where: { $0.name == wkCookie.name && $0.domain == wkCookie.domain })
        }.map { $0.name }
        payload["missingInWeb"] = stored.filter { storedCookie in
            !wk.contains(where: { $0.name == storedCookie.name && $0.domain == storedCookie.domain })
        }.map { $0.name }

        payload["apiExplicitHeader"] = await Cloud189API.shared.rawListFoldersProbe()
        payload["apiSharedCookieStore"] = await plainSessionProbe()

        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private static func plainSessionProbe() async -> [String: Any] {
        var components = URLComponents(string: "https://cloud.189.cn/api/open/file/listFiles.action")
        components?.queryItems = [
            URLQueryItem(name: "pageSize", value: "1"),
            URLQueryItem(name: "pageNum", value: "1"),
            URLQueryItem(name: "mediaType", value: "0"),
            URLQueryItem(name: "folderId", value: "-11"),
            URLQueryItem(name: "iconOption", value: "5"),
            URLQueryItem(name: "orderBy", value: "name"),
            URLQueryItem(name: "descending", value: "false")
        ]
        guard let url = components?.url else {
            return ["error": "bad url"]
        }
        var request = URLRequest(url: url)
        request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Accept")
        request.setValue("https://cloud.189.cn/", forHTTPHeaderField: "Referer")
        request.setValue(Cloud189API.userAgent, forHTTPHeaderField: "User-Agent")
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        let session = URLSession(configuration: config)
        do {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            let body = String(data: data, encoding: .utf8) ?? ""
            return [
                "status": http?.statusCode ?? -1,
                "body": String(body.prefix(300))
            ]
        } catch {
            return ["error": error.localizedDescription]
        }
    }
}
