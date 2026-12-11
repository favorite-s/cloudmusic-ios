import Foundation
import AVFoundation

final class StreamLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let scheme = "cloudmusic-stream"

    private let sourceURL: URL
    private let session: URLSession

    private(set) var lastStatus: Int = 0
    private(set) var lastError: String = ""

    var sourceHost: String { sourceURL.host ?? "" }
    var sourceScheme: String { sourceURL.scheme ?? "" }

    init(url: URL) {
        sourceURL = url
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
        super.init()
    }

    static func makeAsset(for url: URL) -> (AVURLAsset, StreamLoader) {
        let loader = StreamLoader(url: url)
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = scheme
        let fakeURL = components?.url ?? URL(string: "\(scheme)://media")!
        let asset = AVURLAsset(url: fakeURL)
        asset.resourceLoader.setDelegate(loader, queue: DispatchQueue(label: "cloudmusic.stream"))
        return (asset, loader)
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        perform(loadingRequest)
        return true
    }

    private func perform(_ loadingRequest: AVAssetResourceLoadingRequest) {
        var request = URLRequest(url: sourceURL)
        request.setValue(Cloud189API.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://cloud.189.cn/", forHTTPHeaderField: "Referer")

        var rangeStart = 0
        var rangeEnd = 1
        var openEnded = false
        if let dataRequest = loadingRequest.dataRequest {
            rangeStart = Int(dataRequest.requestedOffset)
            if dataRequest.requestsAllDataToEndOfResource {
                openEnded = true
            } else {
                rangeEnd = rangeStart + max(dataRequest.requestedLength, 1) - 1
            }
        }
        if openEnded {
            request.setValue("bytes=\(rangeStart)-", forHTTPHeaderField: "Range")
        } else {
            request.setValue("bytes=\(rangeStart)-\(rangeEnd)", forHTTPHeaderField: "Range")
        }

        let task = session.dataTask(with: request) { [weak self] data, response, error in
            if let http = response as? HTTPURLResponse {
                self?.lastStatus = http.statusCode
                if let info = loadingRequest.contentInformationRequest {
                    info.contentType = http.value(forHTTPHeaderField: "Content-Type") ?? "audio/mpeg"
                    info.isByteRangeAccessSupported = http.statusCode == 206
                    if let total = Self.totalLength(http) {
                        info.contentLength = total
                    } else if let data = data {
                        info.contentLength = Int64(data.count)
                    }
                }
            }
            if let error = error {
                self?.lastError = error.localizedDescription
                loadingRequest.finishLoading(with: error)
                return
            }
            if let data = data, let dataRequest = loadingRequest.dataRequest {
                dataRequest.respond(with: data)
            }
            loadingRequest.finishLoading()
        }
        task.resume()
    }

    private static func totalLength(_ response: HTTPURLResponse) -> Int64? {
        if let contentRange = response.value(forHTTPHeaderField: "Content-Range"),
           let slash = contentRange.lastIndex(of: "/") {
            let total = contentRange[contentRange.index(after: slash)...]
            return Int64(total.trimmingCharacters(in: .whitespaces))
        }
        if let length = response.value(forHTTPHeaderField: "Content-Length") {
            return Int64(length)
        }
        return nil
    }
}
