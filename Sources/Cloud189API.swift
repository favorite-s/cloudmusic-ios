import Foundation

enum CloudAPIError: LocalizedError {
    case notLoggedIn
    case server(String)
    case badURL

    var errorDescription: String? {
        switch self {
        case .notLoggedIn:
            return "登录已失效，请重新登录"
        case .server(let message):
            return message
        case .badURL:
            return "下载地址无效"
        }
    }
}

final class Cloud189API {
    static let shared = Cloud189API()

    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private let baseURL = "https://cloud.189.cn"
    private let session: URLSession

    private lazy var noRedirectSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        return URLSession(configuration: config, delegate: RedirectBlocker(), delegateQueue: nil)
    }()

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    func listFolder(folderId: String, pageNum: Int) async throws -> (files: [CloudFileItem], folders: [CloudFileItem]) {
        let data = try await send(path: "/api/open/file/listFiles.action", query: [
            "pageSize": "60",
            "pageNum": "\(pageNum)",
            "mediaType": "0",
            "folderId": folderId,
            "iconOption": "5",
            "orderBy": "name",
            "descending": "false"
        ])
        let envelope = try JSONDecoder().decode(ListEnvelope.self, from: data)
        try check(envelope.errorCode, envelope.errorMsg, envelope.resCode, envelope.resMessage)
        return (envelope.fileListAO?.fileList ?? [], envelope.fileListAO?.folderList ?? [])
    }

    func fileDownloadURL(fileId: String) async throws -> URL {
        let data = try await send(path: "/api/portal/getFileInfo.action", query: ["fileId": fileId])
        let response = try JSONDecoder().decode(DownloadEnvelope.self, from: data)
        try check(response.errorCode, response.errorMsg, response.resCode, response.resMessage)
        guard var raw = response.downloadUrl, !raw.isEmpty else {
            throw CloudAPIError.server("没有拿到下载地址")
        }
        if raw.hasPrefix("//") {
            raw = "https:" + raw
        }
        if raw.hasPrefix("http://") {
            raw = "https://" + String(raw.dropFirst(7))
        }
        guard let first = URL(string: raw) else {
            throw CloudAPIError.badURL
        }
        return try await followRedirects(from: first)
    }

    func streamURL(fileId: String) async throws -> URL {
        if let cached = StreamURLCache.shared.url(for: fileId) {
            return cached
        }
        let data = try await send(path: "/api/portal/getFileInfo.action", query: ["fileId": fileId])
        let response = try JSONDecoder().decode(DownloadEnvelope.self, from: data)
        try check(response.errorCode, response.errorMsg, response.resCode, response.resMessage)
        guard var raw = response.downloadUrl, !raw.isEmpty else {
            throw CloudAPIError.server("没有拿到下载地址")
        }
        if raw.hasPrefix("//") {
            raw = "https:" + raw
        }
        guard let url = URL(string: raw) else {
            throw CloudAPIError.badURL
        }
        StreamURLCache.shared.store(url, for: fileId)
        return url
    }

    func headBytes(url: URL, count: Int) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("bytes=0-\(max(count, 1) - 1)", forHTTPHeaderField: "Range")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://cloud.189.cn/", forHTTPHeaderField: "Referer")
        let header = SessionStore.shared.cookieHeader()
        if !header.isEmpty {
            request.setValue(header, forHTTPHeaderField: "Cookie")
        }
        let (data, _) = try await session.data(for: request)
        if data.count > count {
            return data.prefix(count)
        }
        return data
    }

    func rawListFoldersProbe() async -> [String: Any] {
        var components = URLComponents(string: baseURL + "/api/open/file/listFiles.action")
        components?.queryItems = [
            URLQueryItem(name: "pageSize", value: "1"),
            URLQueryItem(name: "pageNum", value: "1"),
            URLQueryItem(name: "mediaType", value: "0"),
            URLQueryItem(name: "folderId", value: "-11"),
            URLQueryItem(name: "iconOption", value: "5"),
            URLQueryItem(name: "orderBy", value: "name"),
            URLQueryItem(name: "descending", value: "false"),
            URLQueryItem(name: "noCache", value: String(Int(Date().timeIntervalSince1970 * 1000)))
        ]
        guard let url = components?.url else {
            return ["error": "bad url"]
        }
        var request = URLRequest(url: url)
        request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Accept")
        request.setValue("https://cloud.189.cn/", forHTTPHeaderField: "Referer")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let header = SessionStore.shared.cookieHeader()
        if !header.isEmpty {
            request.setValue(header, forHTTPHeaderField: "Cookie")
        }
        do {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            var result: [String: Any] = [
                "status": http?.statusCode ?? -1,
                "url": http?.url?.absoluteString ?? "",
                "cookieHeaderCount": header.isEmpty ? 0 : header.components(separatedBy: "; ").count
            ]
            let body = String(data: data, encoding: .utf8) ?? ""
            result["body"] = String(body.prefix(500))
            return result
        } catch {
            return ["error": error.localizedDescription]
        }
    }

    private func send(path: String, query: [String: String]) async throws -> Data {
        var components = URLComponents(string: baseURL + path)
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        items.append(URLQueryItem(name: "noCache", value: String(Int(Date().timeIntervalSince1970 * 1000))))
        components?.queryItems = items
        guard let url = components?.url else {
            throw CloudAPIError.badURL
        }
        var request = URLRequest(url: url)
        request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Accept")
        request.setValue("https://cloud.189.cn/", forHTTPHeaderField: "Referer")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let header = SessionStore.shared.cookieHeader()
        if !header.isEmpty {
            request.setValue(header, forHTTPHeaderField: "Cookie")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw CloudAPIError.server("网络请求失败")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw CloudAPIError.notLoggedIn
        }
        return data
    }

    private func followRedirects(from url: URL) async throws -> URL {
        var current = url
        let header = SessionStore.shared.cookieHeader()
        for _ in 0..<5 {
            var request = URLRequest(url: current)
            if !header.isEmpty {
                request.setValue(header, forHTTPHeaderField: "Cookie")
            }
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("https://cloud.189.cn/", forHTTPHeaderField: "Referer")
            let (_, response) = try await noRedirectSession.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return current
            }
            guard (300...399).contains(http.statusCode),
                  let location = http.value(forHTTPHeaderField: "Location"),
                  let next = URL(string: location, relativeTo: current) else {
                return current
            }
            current = next.absoluteURL
        }
        return current
    }

    private func check(_ errorCode: String?, _ errorMsg: String?, _ resCode: Int?, _ resMessage: String?) throws {
        if let code = errorCode, !code.isEmpty {
            if code == "InvalidSessionKey" {
                throw CloudAPIError.notLoggedIn
            }
            throw CloudAPIError.server(errorMsg ?? code)
        }
        if let code = resCode, code != 0 {
            throw CloudAPIError.server(resMessage ?? "接口错误 \(code)")
        }
    }

    private struct ListEnvelope: Decodable {
        let resCode: Int?
        let resMessage: String?
        let errorCode: String?
        let errorMsg: String?
        let fileListAO: Page?

        enum CodingKeys: String, CodingKey {
            case resCode = "res_code"
            case resMessage = "res_message"
            case errorCode
            case errorMsg
            case fileListAO
        }

        struct Page: Decodable {
            let count: Int?
            let fileList: [CloudFileItem]?
            let folderList: [CloudFileItem]?
        }
    }

    private struct DownloadEnvelope: Decodable {
        let resCode: Int?
        let resMessage: String?
        let errorCode: String?
        let errorMsg: String?
        let downloadUrl: String?

        enum CodingKeys: String, CodingKey {
            case resCode = "res_code"
            case resMessage = "res_message"
            case errorCode
            case errorMsg
            case downloadUrl
        }
    }
}

private final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
