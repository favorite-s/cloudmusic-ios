import Foundation
import UIKit

/// 封面缓存：按账号分目录存 `<fileId>.img`；网易云 cloudsearch 找 picUrl。
/// 失败记 3 天 miss，避免反复请求。
@MainActor
final class CoverStore {
    static let shared = CoverStore()

    private var accountKey = ""
    private let memory = NSCache<NSString, UIImage>()
    private var inflight: [String: Task<UIImage?, Never>] = [:]
    private var misses = Set<String>()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 16
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    private init() {}

    func clearMemory() {
        memory.removeAllObjects()
        misses.removeAll()
    }

    func configure(accountKey: String) {
        if self.accountKey != accountKey {
            self.accountKey = accountKey
            memory.removeAllObjects()
            inflight.removeAll()
            misses.removeAll()
        }
        if !accountKey.isEmpty, !AppPaths.coverDir(accountKey).path.isEmpty {
            try? AppPaths.fm.createDirectory(at: AppPaths.coverDir(accountKey), withIntermediateDirectories: true)
        }
    }

    private func memoryKey(_ song: Song) -> NSString { "\(accountKey)|\(song.id)" as NSString }

    private func diskFile(_ song: Song) -> URL {
        AppPaths.coverDir(accountKey).appendingPathComponent(AppPaths.safeFileStem(song.id) + ".img")
    }

    /// 设备级封面副本：已下载 / 本地导入的歌曲换号、退出后仍可显示。
    private func localDiskFile(_ song: Song) -> URL {
        AppPaths.localCoversDir.appendingPathComponent(AppPaths.safeFileStem(song.id) + ".img")
    }

    private func missFile(_ song: Song) -> URL {
        AppPaths.coverDir(accountKey).appendingPathComponent(AppPaths.safeFileStem(song.id) + ".miss")
    }

    private func hasFreshMiss(_ song: Song) -> Bool {
        if misses.contains(song.id) { return true }
        let f = missFile(song)
        guard let attrs = try? AppPaths.fm.attributesOfItem(atPath: f.path),
              let date = attrs[.modificationDate] as? Date else { return false }
        if Date().timeIntervalSince(date) < 3 * 24 * 3600 {
            misses.insert(song.id)
            return true
        }
        try? AppPaths.fm.removeItem(at: f)
        return false
    }

    func cached(_ song: Song) -> UIImage? {
        if let img = memory.object(forKey: memoryKey(song)) { return img }
        if !accountKey.isEmpty {
            let file = diskFile(song)
            if let data = try? Data(contentsOf: file), let img = UIImage(data: data) {
                memory.setObject(img, forKey: memoryKey(song))
                return img
            }
        }
        // 设备级副本（下载 / 本地导入 / 换号 / 退出后仍可显示）
        if let data = try? Data(contentsOf: localDiskFile(song)), let img = UIImage(data: data) {
            memory.setObject(img, forKey: memoryKey(song))
            return img
        }
        return nil
    }

    /// 本地缓存 → 命中即回；否则联网找封面（同 id 并发去重）。
    func load(_ song: Song) async -> UIImage? {
        if let img = cached(song) { return img }
        if !accountKey.isEmpty && hasFreshMiss(song) { return nil }
        let key = "\(accountKey)|\(song.id)"
        if let existing = inflight[key] { return await existing.value }
        let task = Task<UIImage?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            let data = await self.fetchCoverData(song)
            self.inflight.removeValue(forKey: key)
            if let data, let img = UIImage(data: data) {
                self.store(data: data, image: img, song: song)
                return img
            }
            self.markMiss(song)
            return nil
        }
        inflight[key] = task
        return await task.value
    }

    /// 只联网拿封面，不走缓存（供手动刷新时用）。
    func loadFresh(_ song: Song) async -> UIImage? {
        guard let data = await fetchCoverData(song), let img = UIImage(data: data) else { return nil }
        store(data: data, image: img, song: song)
        return img
    }

    private func store(data: Data, image: UIImage, song: Song) {
        try? AppPaths.fm.createDirectory(at: AppPaths.localCoversDir, withIntermediateDirectories: true)
        try? data.write(to: localDiskFile(song), options: .atomic)
        if !accountKey.isEmpty {
            try? AppPaths.fm.createDirectory(at: AppPaths.coverDir(accountKey), withIntermediateDirectories: true)
            try? data.write(to: diskFile(song), options: .atomic)
            try? AppPaths.fm.removeItem(at: missFile(song))
        }
        misses.remove(song.id)
        memory.setObject(image, forKey: memoryKey(song))
    }

    private func markMiss(_ song: Song) {
        misses.insert(song.id)
        guard !accountKey.isEmpty else { return }
        try? Data("1".utf8).write(to: missFile(song))
    }

    // MARK: - NetEase cloudsearch

    private func encodeQuery(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func fetchCoverData(_ song: Song) async -> Data? {
        let raw = SongName.searchQuery(song.name)
        guard !raw.isEmpty else { return nil }
        var queries: [String] = [raw]
        let split = SongName.split(song.name)
        let title = split.title
        let artist = split.artist
        if !title.isEmpty {
            let q = artist.isEmpty ? title : "\(artist) \(title)"
            if !queries.contains(q) { queries.append(q) }
            if !queries.contains(title) { queries.append(title) }
        }
        if let fixedTitle = song.title, !fixedTitle.isEmpty, !queries.contains(fixedTitle) {
            if let a = song.artist, !a.isEmpty {
                queries.append("\(a) \(fixedTitle)")
            }
            queries.append(fixedTitle)
        }
        for query in queries.prefix(4) {
            if let urlString = await searchCoverURL(query) {
                if let data = await downloadImage(urlString), data.count > 1024, UIImage(data: data) != nil {
                    return data
                }
            }
        }
        return nil
    }

    private func searchCoverURL(_ query: String) async -> String? {
        let urlString = "https://music.163.com/api/cloudsearch/pc?s=\(encodeQuery(query))&type=1&limit=1&offset=0"
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        req.setValue(CloudClient.desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue("appver=2.9.7", forHTTPHeaderField: "Cookie")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]],
              let song = songs.first else { return nil }

        var pic = ""
        if let album = song["al"] as? [String: Any], let p = album["picUrl"] as? String {
            pic = p
        }
        if pic.isEmpty, let artists = song["ar"] as? [[String: Any]], let first = artists.first,
           let p = first["img1v1Url"] as? String {
            pic = p
        }
        if pic.isEmpty { return nil }
        if pic.hasPrefix("//") { pic = "https:" + pic }
        if pic.hasPrefix("http://") { pic = "https://" + String(pic.dropFirst(7)) }
        if pic.contains("?") { return pic + "&param=500y500" }
        return pic + "?param=500y500"
    }

    private func downloadImage(_ urlString: String) async -> Data? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue(CloudClient.desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return data
    }
}
