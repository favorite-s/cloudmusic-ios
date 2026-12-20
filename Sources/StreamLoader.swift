import Foundation
import AVFoundation

/// AVPlayer 自定义资源加载器：用带 Cookie/UA/Referer 的 URLSession 请求云盘直链。
/// 来自旧版 iOS 1.2 的验证实现，补上 Cookie 仅发给 189 云盘域名与任务取消。
final class StreamLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let scheme = "cloudmusic-stream"

    private let sourceURL: URL
    private let cookie: String
    private let session: URLSession
    private let lock = NSLock()
    private var tasks: [ObjectIdentifier: URLSessionDataTask] = [:]

    private(set) var lastStatus: Int = 0
    private(set) var lastError: String = ""

    var sourceHost: String { sourceURL.host ?? "" }

    init(url: URL, cookie: String) {
        sourceURL = url
        self.cookie = cookie
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 240
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
        super.init()
    }

    static func makeAsset(for url: URL, cookie: String) -> (AVURLAsset, StreamLoader) {
        let loader = StreamLoader(url: url, cookie: cookie)
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = scheme
        let fakeURL = components?.url ?? URL(string: "\(scheme)://media")!
        let asset = AVURLAsset(url: fakeURL)
        asset.resourceLoader.setDelegate(loader, queue: DispatchQueue(label: "cloudmusic.stream.loader"))
        return (asset, loader)
    }

    private func isCloudHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "https" && (host == "cloud.189.cn" || host.hasSuffix(".cloud.189.cn"))
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        perform(loadingRequest)
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        let key = ObjectIdentifier(loadingRequest)
        lock.lock()
        let task = tasks.removeValue(forKey: key)
        lock.unlock()
        task?.cancel()
    }

    private func perform(_ loadingRequest: AVAssetResourceLoadingRequest) {
        let dataRequest = loadingRequest.dataRequest
        let isInfoOnly = dataRequest == nil

        var start: Int64 = 0
        var end: Int64 = 1
        var openEnded = false
        if let dr = dataRequest {
            start = max(0, dr.requestedOffset)
            if dr.requestsAllDataToEndOfResource {
                openEnded = true
            } else {
                let len = max(Int64(dr.requestedLength), 1)
                end = start + len - 1
            }
        }

        var request = URLRequest(url: sourceURL)
        request.setValue(CloudClient.desktopUA, forHTTPHeaderField: "User-Agent")
        request.setValue("https://cloud.189.cn/", forHTTPHeaderField: "Referer")
        request.timeoutInterval = 40
        if isCloudHost(sourceURL), !cookie.isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        if openEnded {
            request.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
        } else {
            request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        }

        let task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            let key = ObjectIdentifier(loadingRequest)
            self.lock.lock()
            self.tasks.removeValue(forKey: key)
            self.lock.unlock()

            if loadingRequest.isCancelled { return }
            if let error {
                self.lastError = error.localizedDescription
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let http = response as? HTTPURLResponse else {
                let e = NSError(domain: "CloudMusicStream", code: -1,
                                userInfo: [NSLocalizedDescriptionKey: "网络响应无效"])
                loadingRequest.finishLoading(with: e)
                return
            }
            self.lastStatus = http.statusCode

            guard http.statusCode == 200 || http.statusCode == 206 else {
                let msg = "音频流请求失败（HTTP \(http.statusCode)）"
                self.lastError = msg
                let e = NSError(domain: "CloudMusicStream", code: http.statusCode,
                                userInfo: [NSLocalizedDescriptionKey: msg])
                loadingRequest.finishLoading(with: e)
                return
            }

            let payload = data ?? Data()
            if let info = loadingRequest.contentInformationRequest {
                let ct = http.value(forHTTPHeaderField: "Content-Type") ?? "audio/mpeg"
                info.contentType = ct
                info.isByteRangeAccessSupported = http.statusCode == 206 || isInfoOnly
                var total: Int64 = 0
                if let cr = http.value(forHTTPHeaderField: "Content-Range"),
                   let slash = cr.lastIndex(of: "/") {
                    total = Int64(cr[cr.index(after: slash)...].trimmingCharacters(in: .whitespaces)) ?? 0
                }
                if total <= 0 {
                    if http.statusCode == 206, let cl = http.value(forHTTPHeaderField: "Content-Length"),
                       let n = Int64(cl) {
                        total = start + n
                    } else if let cl = http.value(forHTTPHeaderField: "Content-Length"), let n = Int64(cl) {
                        total = n
                    } else {
                        total = Int64(payload.count)
                    }
                }
                info.contentLength = max(0, total)
            }

            if let dr = loadingRequest.dataRequest {
                var body = payload
                if http.statusCode == 200 && start > 0 {
                    if Int(start) < payload.count {
                        body = payload.subdata(in: Int(start)..<payload.count)
                    } else {
                        body = Data()
                    }
                }
                if !body.isEmpty { dr.respond(with: body) }
            }
            loadingRequest.finishLoading()
        }

        lock.lock()
        tasks[ObjectIdentifier(loadingRequest)] = task
        lock.unlock()
        task.resume()
    }
}
