import Foundation
import Security

enum CloudError: LocalizedError, Equatable {
    case notLoggedIn
    case server(String)
    case badURL
    case incomplete(String)
    case upload(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notLoggedIn: return "登录状态已失效，请重新登录"
        case .server(let m): return m
        case .badURL: return "下载地址无效"
        case .incomplete(let m): return m
        case .upload(let m): return m
        case .network(let m): return m
        }
    }

    var isSessionExpired: Bool {
        if case .notLoggedIn = self { return true }
        return false
    }
}

struct CloudBriefInfo {
    let encryptAccount: String
    let userAccount: String
    let nickname: String
    let sessionKey: String
}

struct CloudFile {
    let id: String
    let name: String
    let size: Int64
    let lastOpTime: String
    let isFolder: Bool
}

struct CloudFolderPage {
    let files: [CloudFile]
    let folders: [CloudFile]
    let count: Int?
}

private struct FlexibleInt: Decodable {
    let value: Int
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) { value = i }
        else if let s = try? c.decode(String.self) { value = Int(s) ?? 0 }
        else if let d = try? c.decode(Double.self) { value = Int(d) }
        else { value = 0 }
    }
}

private struct FlexibleInt64: Decodable {
    let value: Int64
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int64.self) { value = i }
        else if let s = try? c.decode(String.self) { value = Int64(s) ?? 0 }
        else if let d = try? c.decode(Double.self) { value = Int64(d) }
        else { value = 0 }
    }
}

private struct RawCloudFile: Decodable {
    let id: FlexibleString?
    let name: String?
    let fileName: String?
    let size: FlexibleInt64?
    let lastOpTime: FlexibleString?
    let isFolder: FlexibleBool?

    enum CodingKeys: String, CodingKey { case id, name, fileName, size, lastOpTime, isFolder }

    var idString: String { (id?.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    var nameString: String {
        let n = name ?? fileName ?? ""
        return n
    }
    var lastTimeString: String { lastOpTime?.value ?? "" }
}

private struct ListResponse: Decodable {
    let res_code: FlexibleInt?
    let res_message: String?
    let errorCode: String?
    let errorMsg: String?
    let fileListAO: FileListAO?

    struct FileListAO: Decodable {
        let count: FlexibleInt?
        let fileList: [RawCloudFile]?
        let folderList: [RawCloudFile]?
    }
}

private struct BriefResponse: Decodable {
    let res_code: FlexibleInt?
    let res_message: String?
    let errorCode: String?
    let errorMsg: String?
    let sessionKey: String?
    let userAccount: String?
    let nickname: String?
    let encryptAccount: String?
}

private struct RsaResponse: Decodable {
    let res_code: FlexibleInt?
    let res_message: String?
    let errorCode: String?
    let errorMsg: String?
    let pkId: String?
    let pubKey: String?
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class CloudClient {
    static let shared = CloudClient()

    nonisolated static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"
    static let cloudBase = "https://cloud.189.cn"
    static let uploadBase = "https://upload.cloud.189.cn/person/"

    var cookieProvider: () -> String = { "" }

    private let plainSession: URLSession
    private let noRedirectDelegate = NoRedirectDelegate()
    private let noRedirectSession: URLSession

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        // 2.3.9：同步/列表单个请求有各自 timeout；resource 上限 90→45s，避免网络切换时一个任务挂 90s（2.3.5 现场曾 98s 才失败）。
        cfg.timeoutIntervalForResource = 45
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        plainSession = URLSession(configuration: cfg)

        let ncfg = URLSessionConfiguration.ephemeral
        ncfg.timeoutIntervalForRequest = 15
        ncfg.timeoutIntervalForResource = 40
        ncfg.httpShouldSetCookies = false
        ncfg.httpCookieStorage = nil
        ncfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        noRedirectSession = URLSession(configuration: ncfg, delegate: noRedirectDelegate, delegateQueue: nil)
    }

    // MARK: - Host safety

    static func isCloudHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), let scheme = url.scheme?.lowercased() else { return false }
        guard scheme == "https" else { return false }
        return host == "cloud.189.cn" || host.hasSuffix(".cloud.189.cn")
    }

    private func request(url: URL, cookie: Bool = true, accept: String? = "application/json;charset=UTF-8") -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
        r.setValue("https://cloud.189.cn/", forHTTPHeaderField: "Referer")
        if let accept { r.setValue(accept, forHTTPHeaderField: "Accept") }
        if cookie && Self.isCloudHost(url) {
            let header = cookieProvider()
            if !header.isEmpty { r.setValue(header, forHTTPHeaderField: "Cookie") }
        }
        return r
    }

    // MARK: - Account

    func getBriefInfo() async throws -> CloudBriefInfo {
        let url = URL(string: Self.cloudBase + "/api/portal/v2/getUserBriefInfo.action")!
        let (data, resp) = try await plainSession.data(for: request(url: url))
        guard let http = resp as? HTTPURLResponse else { throw CloudError.network("网络请求失败") }
        if http.statusCode == 401 || http.statusCode == 403 { throw CloudError.notLoggedIn }
        let decoded: BriefResponse
        do {
            decoded = try JSONDecoder().decode(BriefResponse.self, from: data)
        } catch {
            throw CloudError.server("账号信息解析失败")
        }
        if let ec = decoded.errorCode, !ec.isEmpty {
            if ec == "InvalidSessionKey" { throw CloudError.notLoggedIn }
            throw CloudError.server(decoded.errorMsg ?? ec)
        }
        if let rc = decoded.res_code?.value, rc != 0 {
            if let msg = decoded.res_message, msg.contains("InvalidSessionKey") { throw CloudError.notLoggedIn }
            throw CloudError.server(decoded.res_message ?? "账号信息读取失败（\(rc)）")
        }
        guard let enc = decoded.encryptAccount, !enc.isEmpty else {
            throw CloudError.notLoggedIn
        }
        return CloudBriefInfo(encryptAccount: enc,
                              userAccount: decoded.userAccount ?? "",
                              nickname: decoded.nickname ?? "",
                              sessionKey: decoded.sessionKey ?? "")
    }

    // MARK: - Listing

    func listFolder(folderId: String, pageNum: Int, pageSize: Int = 60,
                    timeout: TimeInterval = 20) async throws -> CloudFolderPage {
        var comps = URLComponents(string: Self.cloudBase + "/api/open/file/listFiles.action")!
        comps.queryItems = [
            URLQueryItem(name: "pageSize", value: String(pageSize)),
            URLQueryItem(name: "pageNum", value: String(pageNum)),
            URLQueryItem(name: "mediaType", value: "0"),
            URLQueryItem(name: "folderId", value: folderId),
            URLQueryItem(name: "iconOption", value: "5"),
            URLQueryItem(name: "orderBy", value: "name"),
            URLQueryItem(name: "descending", value: "false"),
            URLQueryItem(name: "noCache", value: String(nowMillis()))
        ]
        guard let url = comps.url else { throw CloudError.badURL }
        var req = request(url: url)
        req.timeoutInterval = timeout
        let (data, resp) = try await plainSession.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw CloudError.network("网络请求失败") }
        if http.statusCode == 401 || http.statusCode == 403 { throw CloudError.notLoggedIn }
        let text = String(data: data, encoding: .utf8) ?? ""
        if text.contains("\"errorCode\"") && text.contains("InvalidSessionKey") { throw CloudError.notLoggedIn }
        let decoded: ListResponse
        do {
            decoded = try JSONDecoder().decode(ListResponse.self, from: data)
        } catch {
            throw CloudError.incomplete("列表响应无法解析")
        }
        if let ec = decoded.errorCode, !ec.isEmpty {
            if ec == "InvalidSessionKey" { throw CloudError.notLoggedIn }
            throw CloudError.server(decoded.errorMsg ?? ec)
        }
        if let rc = decoded.res_code?.value, rc != 0 {
            throw CloudError.server(decoded.res_message ?? "接口错误 \(rc)")
        }
        guard let ao = decoded.fileListAO, let rawFiles = ao.fileList else {
            throw CloudError.incomplete("列表响应缺少 fileListAO/fileList")
        }
        let files = rawFiles.compactMap { raw -> CloudFile? in
            let id = raw.idString
            let name = raw.nameString
            guard !id.isEmpty, !name.isEmpty else { return nil }
            return CloudFile(id: id, name: name, size: raw.size?.value ?? 0,
                             lastOpTime: raw.lastTimeString,
                             isFolder: raw.isFolder?.value ?? false)
        }
        let folders = (ao.folderList ?? []).compactMap { raw -> CloudFile? in
            let id = raw.idString
            let name = raw.nameString
            guard !id.isEmpty, !name.isEmpty else { return nil }
            return CloudFile(id: id, name: name, size: raw.size?.value ?? 0,
                             lastOpTime: raw.lastTimeString, isFolder: true)
        }
        return CloudFolderPage(files: files, folders: folders, count: ao.count?.value)
    }

    /// 根目录全部文件（分页，供同步名单查找）。
    /// 2.3.8：pageSize 60 → 100（真机根目录约 72 项：以前 60+12 要串行请求 2 页，现在 1 页拿完；
    /// 上传路径要 list 3 次，单这一项约省 1–2 个 RTT）。
    func listRootFilesAll() async throws -> [CloudFile] {
        var out: [CloudFile] = []
        var page = 1
        let pageSize = 100
        while page <= 200 {
            let result = try await listFolder(folderId: "-11", pageNum: page, pageSize: pageSize, timeout: 10)
            out.append(contentsOf: result.files.filter { !$0.isFolder })
            let got = result.files.count + result.folders.count
            if let count = result.count {
                if page * pageSize >= count { break }
            }
            if got < pageSize { break }
            page += 1
        }
        return out
    }

    /// 根目录下指定名称的文件夹（轻量刷新 `/云盘音乐` 用；只分页读根目录，不全盘扫描）。
    func findRootFolder(named name: String) async throws -> CloudFile? {
        let target = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var page = 1
        while page <= 20 {
            let r = try await listFolder(folderId: "-11", pageNum: page, pageSize: 60)
            if let hit = r.folders.first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == target }) {
                return hit
            }
            let got = r.files.count + r.folders.count
            if let count = r.count, page * 60 >= count { break }
            if got < 60 { break }
            page += 1
        }
        return nil
    }

    /// 某个文件夹的全部文件（只该目录，不递归、不扫全盘）；用于上传后跨端互见的 B 轻量刷新。
    func listFolderAllFiles(folderId: String, pageSize: Int = 100) async throws -> [CloudFile] {
        var out: [CloudFile] = []
        var page = 1
        while page <= 50 {
            let r = try await listFolder(folderId: folderId, pageNum: page, pageSize: pageSize)
            out.append(contentsOf: r.files.filter { !$0.isFolder })
            let got = r.files.count + r.folders.count
            if let count = r.count, page * pageSize >= count { break }
            if got < pageSize { break }
            page += 1
        }
        return out
    }

    // MARK: - Nonisolated light folder listing (B: off the main actor)
    //
    // CloudClient 是 @MainActor；B 每 20s 轻量 list `/云盘音乐` 若走上面的 listFolder，
    // 1135 个文件的 12 页 JSON 解码都在主线程 → 会周期性卡顿。
    // 这里给 B 用独立非隔离的 URLSession + 解码（相同 URL / 响应结构 / Cookie），避免占主线程。

    nonisolated private static let lightSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 60
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    nonisolated static func lightListFolderPage(folderId: String, pageNum: Int, pageSize: Int = 60,
                                                cookie: String) async throws -> CloudFolderPage {
        var comps = URLComponents(string: "https://cloud.189.cn/api/open/file/listFiles.action")!
        comps.queryItems = [
            URLQueryItem(name: "pageSize", value: String(pageSize)),
            URLQueryItem(name: "pageNum", value: String(pageNum)),
            URLQueryItem(name: "mediaType", value: "0"),
            URLQueryItem(name: "folderId", value: folderId),
            URLQueryItem(name: "iconOption", value: "5"),
            URLQueryItem(name: "orderBy", value: "name"),
            URLQueryItem(name: "descending", value: "false"),
            URLQueryItem(name: "noCache", value: String(nowMillis()))
        ]
        guard let url = comps.url else { throw CloudError.badURL }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://cloud.189.cn/", forHTTPHeaderField: "Referer")
        req.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Accept")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        let (data, resp) = try await lightSession.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw CloudError.network("网络请求失败") }
        if http.statusCode == 401 || http.statusCode == 403 { throw CloudError.notLoggedIn }
        let text = String(data: data, encoding: .utf8) ?? ""
        if text.contains("\"errorCode\"") && text.contains("InvalidSessionKey") { throw CloudError.notLoggedIn }
        let decoded: ListResponse
        do { decoded = try JSONDecoder().decode(ListResponse.self, from: data) }
        catch { throw CloudError.incomplete("列表响应无法解析") }
        if let ec = decoded.errorCode, !ec.isEmpty {
            if ec == "InvalidSessionKey" { throw CloudError.notLoggedIn }
            throw CloudError.server(decoded.errorMsg ?? ec)
        }
        if let rc = decoded.res_code?.value, rc != 0 {
            throw CloudError.server(decoded.res_message ?? "接口错误 \(rc)")
        }
        guard let ao = decoded.fileListAO, let rawFiles = ao.fileList else {
            throw CloudError.incomplete("列表响应缺少 fileListAO/fileList")
        }
        let files = rawFiles.compactMap { raw -> CloudFile? in
            let id = raw.idString, name = raw.nameString
            guard !id.isEmpty, !name.isEmpty else { return nil }
            return CloudFile(id: id, name: name, size: raw.size?.value ?? 0,
                             lastOpTime: raw.lastTimeString, isFolder: raw.isFolder?.value ?? false)
        }
        let folders = (ao.folderList ?? []).compactMap { raw -> CloudFile? in
            let id = raw.idString, name = raw.nameString
            guard !id.isEmpty, !name.isEmpty else { return nil }
            return CloudFile(id: id, name: name, size: raw.size?.value ?? 0,
                             lastOpTime: raw.lastTimeString, isFolder: true)
        }
        return CloudFolderPage(files: files, folders: folders, count: ao.count?.value)
    }

    /// 非隔离：只分页读根目录找 `/云盘音乐` 文件夹。
    nonisolated static func lightFindRootFolder(named name: String, cookie: String) async throws -> CloudFile? {
        let target = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var page = 1
        while page <= 20 {
            let r = try await lightListFolderPage(folderId: "-11", pageNum: page, pageSize: 60, cookie: cookie)
            if let hit = r.folders.first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == target }) {
                return hit
            }
            let got = r.files.count + r.folders.count
            if let count = r.count, page * 60 >= count { break }
            if got < 60 { break }
            page += 1
        }
        return nil
    }

    /// 非隔离：只列该目录（不递归），用于 B。
    nonisolated static func lightListFolderAllFiles(folderId: String, cookie: String,
                                                    pageSize: Int = 100) async throws -> [CloudFile] {
        var out: [CloudFile] = []
        var page = 1
        while page <= 50 {
            let r = try await lightListFolderPage(folderId: folderId, pageNum: page, pageSize: pageSize, cookie: cookie)
            out.append(contentsOf: r.files.filter { !$0.isFolder })
            let got = r.files.count + r.folders.count
            if let count = r.count, page * pageSize >= count { break }
            if got < pageSize { break }
            page += 1
        }
        return out
    }

    // MARK: - Download URL resolution

    private static func stripLimitRate(_ input: String) -> String {
        var s = input
        s = s.replacingOccurrences(of: "(?i)&limitrate=[^&]*", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)\\?limitrate=[^&]*&", with: "?", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)\\?limitrate=[^&]*$", with: "", options: .regularExpression)
        return s
    }

    private static func normalizeURLString(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("//") { s = "https:" + s }
        return stripLimitRate(s)
    }

    private func findString(_ object: Any, keys: [String], depth: Int = 0) -> String? {
        guard depth < 6 else { return nil }
        if let dict = object as? [String: Any] {
            for key in keys {
                if let v = dict[key] as? String, !v.isEmpty { return v }
            }
            for (_, v) in dict {
                if let hit = findString(v, keys: keys, depth: depth + 1) { return hit }
            }
        } else if let arr = object as? [Any] {
            for v in arr {
                if let hit = findString(v, keys: keys, depth: depth + 1) { return hit }
            }
        }
        return nil
    }

    private func fetchJSONObject(url: URL, timeout: TimeInterval = 20) async throws -> [String: Any] {
        var req = request(url: url)
        req.timeoutInterval = timeout
        let (data, resp) = try await plainSession.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw CloudError.network("网络请求失败") }
        if http.statusCode == 401 || http.statusCode == 403 { throw CloudError.notLoggedIn }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CloudError.server("接口返回无法解析")
        }
        if let ec = obj["errorCode"] as? String, !ec.isEmpty {
            if ec == "InvalidSessionKey" { throw CloudError.notLoggedIn }
            throw CloudError.server((obj["errorMsg"] as? String) ?? ec)
        }
        if let rc = (obj["res_code"] as? NSNumber)?.intValue, rc != 0 {
            let msg = (obj["res_message"] as? String) ?? ""
            if msg.contains("InvalidSessionKey") { throw CloudError.notLoggedIn }
            throw CloudError.server(msg.isEmpty ? "接口错误 \(rc)" : msg)
        }
        return obj
    }

    private func getFileInfoDownloadURL(fileId: String, timeout: TimeInterval = 20) async throws -> String? {
        var comps = URLComponents(string: Self.cloudBase + "/api/portal/getFileInfo.action")!
        comps.queryItems = [URLQueryItem(name: "fileId", value: fileId)]
        guard let url = comps.url else { throw CloudError.badURL }
        let obj = try await fetchJSONObject(url: url, timeout: timeout)
        return findString(obj, keys: ["downloadUrl"])
    }

    private func getFastDownloadURL(fileId: String, timeout: TimeInterval = 20) async throws -> String? {
        var comps = URLComponents(string: Self.cloudBase + "/api/open/file/getFileDownloadUrl.action")!
        comps.queryItems = [
            URLQueryItem(name: "noCache", value: String(nowMillis())),
            URLQueryItem(name: "fileId", value: fileId),
            URLQueryItem(name: "dt", value: "1")
        ]
        guard let url = comps.url else { throw CloudError.badURL }
        let obj = try await fetchJSONObject(url: url, timeout: timeout)
        return findString(obj, keys: ["fileDownloadUrl"])
    }

    private func followCloudRedirects(from input: URL, timeout: TimeInterval = 15,
                                      maxHops: Int = 4) async throws -> URL {
        var current = input
        for _ in 0..<maxHops {
            var req = request(url: current, accept: "*/*")
            req.timeoutInterval = timeout
            let (_, resp) = try await noRedirectSession.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return current }
            if (300..<400).contains(http.statusCode),
               let location = http.value(forHTTPHeaderField: "Location"),
               let next = URL(string: location, relativeTo: current) {
                let nextStr = Self.stripLimitRate(next.absoluteURL.absoluteString)
                guard let nextURL = URL(string: nextStr) else { return current }
                if !nextStr.contains("downloadFile.action") { return nextURL }
                current = nextURL
                continue
            }
            if (200..<300).contains(http.statusCode) { return current }
            if http.statusCode == 401 || http.statusCode == 403 { throw CloudError.notLoggedIn }
            throw CloudError.server("直链解析失败（HTTP \(http.statusCode)）")
        }
        return current
    }

    /// 解析一首歌的可播放/可下载 URL。
    func resolveStreamURL(fileId: String, timeout: TimeInterval = 20,
                          redirectTimeout: TimeInterval = 15) async throws -> URL {
        var raw: String?
        var firstError: Error?
        do {
            raw = try await getFileInfoDownloadURL(fileId: fileId, timeout: timeout)
        } catch let e as CloudError where e.isSessionExpired {
            throw e
        } catch {
            firstError = error
        }
        if raw == nil || raw?.isEmpty == true {
            do {
                raw = try await getFastDownloadURL(fileId: fileId, timeout: timeout)
            } catch let e as CloudError where e.isSessionExpired {
                throw e
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        guard let raw, !raw.isEmpty else {
            throw firstError ?? CloudError.server("没有拿到下载地址")
        }
        let normalized = Self.normalizeURLString(raw)
        guard let url = URL(string: normalized) else { throw CloudError.badURL }
        if normalized.contains("downloadFile.action") {
            return try await followCloudRedirects(from: url, timeout: redirectTimeout, maxHops: 4)
        }
        return url
    }

    // MARK: - File download

    func downloadFileData(fileId: String) async throws -> Data {
        var lastError: Error?
        for attempt in 0..<2 {
            do {
                // 2.3.9：同步名单下载专用短超时（取直链 8s / 每跳重定向 5s 最多 4 跳 / 数据 8s）；
                // 2.3.5 现场网络切换时曾出现 sync 98.4s 才 "请求超时"（25s 下载 ×2 + 多跳 15s 叠加）。
                let url = try await resolveStreamURL(fileId: fileId, timeout: 8, redirectTimeout: 5)
                var req = request(url: url, accept: "*/*")
                req.timeoutInterval = 8
                let (data, resp) = try await plainSession.data(for: req)
                guard let http = resp as? HTTPURLResponse else { throw CloudError.network("网络请求失败") }
                if (200..<300).contains(http.statusCode) {
                    let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    if contentType.contains("text/html") { throw CloudError.server("下载返回了网页而不是文件") }
                    return data
                }
                lastError = CloudError.server("下载名单失败（HTTP \(http.statusCode)）")
                if attempt == 0 && (http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 416) { continue }
                throw lastError!
            } catch let e as CloudError where e.isSessionExpired {
                throw e
            } catch {
                lastError = error
                // 超时立即失败，交给 sync 的 15/45/120s 退避重试；不再第二次白等一遍超时。
                if let u = error as? URLError, u.code == .timedOut { throw error }
                if attempt == 0 { continue }
            }
        }
        throw lastError ?? CloudError.network("下载失败")
    }

    // MARK: - Upload (web person API: AES-ECB params + HMAC-SHA1 + RSA)

    private struct UploadSession {
        let sessionKey: String
        let pkId: String
        let publicKey: SecKey
    }

    private func getRsaKey() async throws -> (pkId: String, pubKey: String) {
        let url = URL(string: Self.cloudBase + "/api/security/generateRsaKey.action")!
        let (data, resp) = try await plainSession.data(for: request(url: url))
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CloudError.upload("获取上传密钥失败")
        }
        let decoded: RsaResponse
        do { decoded = try JSONDecoder().decode(RsaResponse.self, from: data) }
        catch { throw CloudError.upload("上传密钥响应解析失败") }
        if let ec = decoded.errorCode, !ec.isEmpty {
            if ec == "InvalidSessionKey" { throw CloudError.notLoggedIn }
            throw CloudError.upload(decoded.errorMsg ?? ec)
        }
        guard let pkId = decoded.pkId, let pub = decoded.pubKey, !pkId.isEmpty, !pub.isEmpty else {
            throw CloudError.upload("上传密钥为空")
        }
        return (pkId, pub)
    }

    private func uploadApiCall(endpoint: String, params: [String: String],
                               session: UploadSession) async throws -> [String: Any] {
        let secret = CryptoSupport.randomHex(byteCount: 12) // 24 ASCII hex chars
        guard let keyData = String(secret.prefix(16)).data(using: .utf8) else {
            throw CloudError.upload("上传密钥生成失败")
        }
        let sorted = params.keys.sorted()
        let plain = sorted.map { "\($0)=\(params[$0] ?? "")" }.joined(separator: "&")
        guard let plainData = plain.data(using: .utf8),
              let cipherData = CryptoSupport.aesECBEncrypt(plainData, key: keyData) else {
            throw CloudError.upload("上传参数加密失败")
        }
        let cipherHex = CryptoSupport.hex(cipherData)
        let date = String(nowMillis())
        let path = "/person/\(endpoint)"
        let signText = "SessionKey=\(session.sessionKey)&Operate=GET&RequestURI=\(path)&Date=\(date)&params=\(cipherHex)"
        let signature = CryptoSupport.hmacSHA1Hex(key: secret, text: signText)
        guard let encData = CryptoSupport.rsaEncryptPKCS1(Data(secret.utf8), publicKey: session.publicKey) else {
            throw CloudError.upload("上传密钥加密失败")
        }
        let headers: [String: String] = [
            "Accept": "application/json;charset=UTF-8",
            "Referer": "https://cloud.189.cn/",
            "Cookie": cookieProvider(),
            "SessionKey": session.sessionKey,
            "Signature": signature,
            "X-Request-Date": date,
            "X-Request-ID": UUID().uuidString.lowercased(),
            "EncryptionText": encData.base64EncodedString(),
            "PkId": session.pkId
        ]
        guard let url = URL(string: Self.uploadBase + endpoint + "?params=" + cipherHex) else {
            throw CloudError.upload("上传接口地址无效")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 30
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await plainSession.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CloudError.upload("上传接口 \(endpoint) 请求失败")
        }
        if data.isEmpty { return [:] }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CloudError.upload("上传接口 \(endpoint) 返回无法解析")
        }
        if let code = obj["code"] as? String, code != "SUCCESS" {
            if code == "InvalidSessionKey" { throw CloudError.notLoggedIn }
            let msg = (obj["message"] as? String) ?? (obj["msg"] as? String) ?? code
            throw CloudError.upload("上传接口 \(endpoint) 失败：\(msg)")
        }
        if let ok = obj["success"] as? Bool, !ok {
            throw CloudError.upload("上传接口 \(endpoint) 未成功")
        }
        return obj
    }

    /// 上传新名单文件到云盘根目录（一个分片）。成功后调用方需重新列目录确认。
    func uploadRootFile(name: String, data: Data) async throws {
        guard data.count <= 10 * 1024 * 1024 else {
            throw CloudError.upload("名单文件超过单分片大小")
        }
        // 2.3.8：getBriefInfo 与 getRsaKey 互不依赖，并发取；上传链路从 6 个串行 RTT 降到 5 个。
        async let briefTask = getBriefInfo()
        async let rsaTask = getRsaKey()
        let brief = try await briefTask
        guard !brief.sessionKey.isEmpty else { throw CloudError.upload("云盘会话缺少 sessionKey") }
        let rsa = try await rsaTask
        guard let pubKey = CryptoSupport.rsaPublicKey(pem: rsa.pubKey) else {
            throw CloudError.upload("上传公钥解析失败")
        }
        let session = UploadSession(sessionKey: brief.sessionKey, pkId: rsa.pkId, publicKey: pubKey)

        let md5Hex = CryptoSupport.md5Hex(data)
        let md5Base64 = CryptoSupport.md5Base64(data)

        let initParams: [String: String] = [
            "parentFolderId": "-11",
            "fileName": CryptoSupport.percentEncode(name),
            "fileSize": String(data.count),
            "sliceSize": String(10 * 1024 * 1024),
            "lazyCheck": "1"
        ]
        let initJson = try await uploadApiCall(endpoint: "initMultiUpload", params: initParams, session: session)
        guard let initData = initJson["data"] as? [String: Any],
              let uploadId = initData["uploadFileId"] as? String, !uploadId.isEmpty else {
            throw CloudError.upload("上传初始化未返回 uploadFileId")
        }

        let urlJson = try await uploadApiCall(endpoint: "getMultiUploadUrls",
                                              params: ["uploadFileId": uploadId, "partInfo": "1-\(md5Base64)"],
                                              session: session)
        guard let uploadUrls = urlJson["uploadUrls"] as? [String: Any],
              let part = uploadUrls["partNumber_1"] as? [String: Any],
              let requestURLString = part["requestURL"] as? String,
              let requestURL = URL(string: requestURLString) else {
            throw CloudError.upload("上传接口未返回分片地址")
        }
        let requestHeader = (part["requestHeader"] as? String) ?? ""
        var putHeaders: [String: String] = [:]
        for pair in CryptoSupport.percentDecode(requestHeader).components(separatedBy: "&") {
            if let eq = pair.firstIndex(of: "="), eq != pair.startIndex {
                let k = String(pair[..<eq])
                let v = String(pair[pair.index(after: eq)...])
                putHeaders[k] = v
            }
        }
        var put = URLRequest(url: requestURL)
        put.httpMethod = "PUT"
        put.timeoutInterval = 40
        for (k, v) in putHeaders { put.setValue(v, forHTTPHeaderField: k) }
        put.httpBody = data
        let (putData, putResp) = try await plainSession.data(for: put)
        guard let putHTTP = putResp as? HTTPURLResponse, (200..<300).contains(putHTTP.statusCode) else {
            let code = (putResp as? HTTPURLResponse)?.statusCode ?? -1
            let body = String(data: putData.prefix(120), encoding: .utf8) ?? ""
            throw CloudError.upload("上传分片失败（HTTP \(code)\(body.isEmpty ? "" : " \(body)")）")
        }
        let etag = (putHTTP.value(forHTTPHeaderField: "ETag") ?? "")
            .replacingOccurrences(of: "\"", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard !etag.isEmpty, etag == md5Hex.uppercased() else {
            throw CloudError.upload("上传分片校验失败（ETag 不一致）")
        }

        let commitJson = try await uploadApiCall(endpoint: "commitMultiUploadFile",
                                                 params: [
                                                    "uploadFileId": uploadId,
                                                    "fileMd5": md5Hex,
                                                    "sliceMd5": md5Hex,
                                                    "lazyCheck": "1",
                                                    "isLog": "0",
                                                    "opertype": "1"
                                                 ],
                                                 session: session)
        if let code = commitJson["code"] as? String, code != "SUCCESS" {
            throw CloudError.upload("提交上传失败（\(code)）")
        }
    }

    func deleteRootFile(id: String) async -> Bool {
        var comps = URLComponents(string: Self.cloudBase + "/api/open/file/deleteFile.action")!
        comps.queryItems = [URLQueryItem(name: "fileId", value: id)]
        guard let url = comps.url else { return false }
        var req = request(url: url)
        req.httpMethod = "POST"
        do {
            let (data, resp) = try await plainSession.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return false }
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let rc = (obj["res_code"] as? NSNumber)?.intValue { return rc == 0 }
                if let code = obj["code"] as? String { return code == "SUCCESS" }
            }
            return true
        } catch {
            return false
        }
    }
}
