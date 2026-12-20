import Foundation

enum DownloadError: LocalizedError {
    case http(Int)
    case badResponse
    case sizeMismatch(Int64, Int64)
    case badURL

    var errorDescription: String? {
        switch self {
        case .http(let code): return "下载请求失败（HTTP \(code)）"
        case .badResponse: return "下载响应无效"
        case .sizeMismatch(let got, let want): return "下载大小不符（\(got) / \(want)）"
        case .badURL: return "下载地址无效"
        }
    }
}

/// 多块并发（4 路、2MB/块）的可暂停续传下载器，用于手动下载与自动滚动缓存。
/// 分块落在临时目录，全部完成后再合并成最终文件；暂停后重新 start 会只补齐缺失分块。
@MainActor
final class AudioDownloader {
    let jobId: String
    let song: Song
    let destination: URL
    let partsDir: URL

    private let chunkSize: Int64 = 2 * 1024 * 1024
    private let concurrency = 4
    private(set) var isRunning = false
    private var task: Task<Void, Never>?

    var onProgress: ((Int64) -> Void)?
    var onComplete: ((Error?) -> Void)?

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 600
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    init(jobId: String, song: Song, destination: URL, partsDir: URL) {
        self.jobId = jobId
        self.song = song
        self.destination = destination
        self.partsDir = partsDir
    }

    private var totalSize: Int64 { max(0, song.size) }
    private var chunkCount: Int { Int((totalSize + chunkSize - 1) / chunkSize) }

    private func partURL(_ index: Int) -> URL {
        partsDir.appendingPathComponent("\(index).part")
    }

    private func expectedLength(_ index: Int) -> Int64 {
        let start = Int64(index) * chunkSize
        return min(chunkSize, totalSize - start)
    }

    /// 已完整落盘的分块总字节数。
    func completedBytes() -> Int64 {
        guard chunkCount > 0 else { return 0 }
        var total: Int64 = 0
        for i in 0..<chunkCount where AppPaths.fileSize(partURL(i)) == expectedLength(i) {
            total += expectedLength(i)
        }
        return total
    }

    func start() {
        guard !isRunning else { return }
        guard totalSize > 0 else { onComplete?(DownloadError.sizeMismatch(0, totalSize)); return }
        isRunning = true
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.run()
                self.isRunning = false
                self.task = nil
                if Task.isCancelled {
                    self.onComplete?(CancellationError())
                } else {
                    self.onComplete?(nil)
                }
            } catch {
                self.isRunning = false
                self.task = nil
                if error is CancellationError || Task.isCancelled {
                    self.onComplete?(CancellationError())
                } else {
                    self.onComplete?(error)
                }
            }
        }
    }

    /// 暂停：取消当前任务但保留已下载分块，下次 start() 续传。
    func pause() {
        task?.cancel()
        task = nil
        isRunning = false
    }

    /// 彻底取消并清理临时分块。
    func cancelAndClean() {
        task?.cancel()
        task = nil
        isRunning = false
        try? AppPaths.fm.removeItem(at: partsDir)
    }

    static func cleanParts(_ dir: URL) {
        try? AppPaths.fm.removeItem(at: dir)
    }

    private func run() async throws {
        try? AppPaths.fm.createDirectory(at: partsDir, withIntermediateDirectories: true)
        let count = chunkCount
        onProgress?(completedBytes())

        var url = try await CloudClient.shared.resolveStreamURL(fileId: song.id)
        var round = 0
        while true {
            if Task.isCancelled { throw CancellationError() }
            var pending: [Int] = []
            for i in 0..<count where AppPaths.fileSize(partURL(i)) != expectedLength(i) {
                pending.append(i)
            }
            if pending.isEmpty { break }

            do {
                for batchStart in stride(from: 0, to: pending.count, by: concurrency) {
                    if Task.isCancelled { throw CancellationError() }
                    let batch = Array(pending[batchStart..<min(batchStart + concurrency, pending.count)])
                    try await withThrowingTaskGroup(of: Void.self) { group in
                        for idx in batch {
                            group.addTask { @MainActor [weak self] in
                                guard let self else { throw CancellationError() }
                                try await self.downloadChunk(idx, url: url)
                                self.onProgress?(self.completedBytes())
                            }
                        }
                        try await group.waitForAll()
                    }
                }
                break
            } catch {
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
                round += 1
                if round > 3 { throw error }
                // 直链过期 / 403：重新解析后继续补齐尚未完成的分块。
                url = try await CloudClient.shared.resolveStreamURL(fileId: song.id)
                onProgress?(completedBytes())
            }
        }

        try Task.checkCancellation()
        try mergeParts(count: count)
        try? AppPaths.fm.removeItem(at: partsDir)
        onProgress?(totalSize)
    }

    private func downloadChunk(_ index: Int, url: URL) async throws {
        if Task.isCancelled { throw CancellationError() }
        let start = Int64(index) * chunkSize
        let expected = expectedLength(index)
        let end = start + expected - 1
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        req.setValue(CloudClient.desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://cloud.189.cn/", forHTTPHeaderField: "Referer")
        if CloudClient.isCloudHost(url) {
            let cookie = CloudClient.shared.cookieProvider()
            if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        }
        req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw DownloadError.badResponse }
        guard http.statusCode == 206 || http.statusCode == 200 else {
            throw DownloadError.http(http.statusCode)
        }
        var body = data
        if http.statusCode == 200 && start > 0 {
            guard Int(start) < data.count else { throw DownloadError.badResponse }
            body = data.subdata(in: Int(start)..<min(data.count, Int(end) + 1))
        }
        guard Int64(body.count) == expected else {
            throw DownloadError.sizeMismatch(Int64(body.count), expected)
        }
        try body.write(to: partURL(index), options: .atomic)
    }

    private func mergeParts(count: Int) throws {
        let parent = destination.deletingLastPathComponent()
        try? AppPaths.fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let tmp = parent.appendingPathComponent(destination.lastPathComponent + ".merging-\(UUID().uuidString.prefix(6))")
        AppPaths.fm.createFile(atPath: tmp.path, contents: nil)
        guard let out = try? FileHandle(forWritingTo: tmp) else {
            throw DownloadError.badResponse
        }
        defer { try? out.close() }
        var total: Int64 = 0
        for i in 0..<count {
            let part = partURL(i)
            let data = try Data(contentsOf: part, options: .mappedIfSafe)
            try out.write(contentsOf: data)
            total += Int64(data.count)
        }
        try out.synchronize()
        if abs(total - totalSize) > 1024 {
            try? AppPaths.fm.removeItem(at: tmp)
            throw DownloadError.sizeMismatch(total, totalSize)
        }
        if AppPaths.fm.fileExists(atPath: destination.path) {
            try? AppPaths.fm.removeItem(at: destination)
        }
        try AppPaths.fm.moveItem(at: tmp, to: destination)
    }
}
