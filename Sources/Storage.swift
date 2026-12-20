import Foundation

/// 应用数据目录。缓存类数据放 Application Support；手动下载放“文件”App 可见的 Documents 下。
enum AppPaths {
    static let fm = FileManager.default

    static let appSupport: URL = {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("CloudMusic", isDirectory: true)
    }()

    static let documents: URL = {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }()

    static let root = appSupport
    static let logsDir = root.appendingPathComponent("logs", isDirectory: true)
    static let accountsDir = root.appendingPathComponent("accounts", isDirectory: true)
    static let downloadPartsDir = root.appendingPathComponent("download_parts", isDirectory: true)
    static let downloadsDir = documents.appendingPathComponent("云盘音乐下载", isDirectory: true)
    static let diagnosticsDir = documents.appendingPathComponent("云盘音乐日志", isDirectory: true)
    /// 本机原有 / 导入的音频（非云盘下载）；Files App 可见，设备级、不跟账号。
    static let localMusicDir = documents.appendingPathComponent("本地音乐", isDirectory: true)
    /// 设备级封面副本（下载 / 本地音乐用，换号 / 退出后仍可显示）。
    static let localCoversDir = root.appendingPathComponent("local_covers", isDirectory: true)

    static let settings = root.appendingPathComponent("settings.json")
    /// 旧版全局曲库（会迁移给当前账号，见 AppPaths.migrateLegacyLibrary）。
    static let library = root.appendingPathComponent("library.json")
    /// 设备级歌词层（已下载 / 本地导入：chosen + auto + offset；不跟账号走）。
    static let localLyrics = root.appendingPathComponent("local_lyrics.json")
    static let session = root.appendingPathComponent("session.json")
    static let account = root.appendingPathComponent("account.json")
    static let favorites = root.appendingPathComponent("favorites.json")
    static let deleted = root.appendingPathComponent("deleted.json")
    static let sync = root.appendingPathComponent("sync_state.json")
    static let recent = root.appendingPathComponent("recent.json")
    static let downloads = root.appendingPathComponent("downloads.json")
    static let playback = root.appendingPathComponent("playback.json")
    /// 用户自己配置的在线音乐源（不内置默认；17 个 LX 只作一次性用户配置导入）。
    static let onlineSources = root.appendingPathComponent("online-sources.json")
    static let logFile = logsDir.appendingPathComponent("diag.log")
    static let logRotated = logsDir.appendingPathComponent("diag.1.log")

    static func ensureDirectories() {
        for dir in [root, logsDir, accountsDir, downloadPartsDir, downloadsDir, diagnosticsDir,
                    localMusicDir, localCoversDir] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    /// 云盘曲库按账号保存（`accounts/<key>/library.json`）；退出后保留，换号互不影响。
    static func libraryFile(_ key: String) -> URL {
        accountDir(key).appendingPathComponent("library.json")
    }

    /// 把旧版全局 library.json 迁移给当前账号（仅当该账号还没有自己的库、且正是上次登录的账号时）；
    /// 避免退出后换另一个账号时把旧账号的库迁移给新账号。迁移后不再保留旧文件。
    static func migrateLegacyLibraryIfNeeded(_ key: String, previousKey: String) {
        guard !key.isEmpty, previousKey == key else { return }
        let dest = libraryFile(key)
        guard !fm.fileExists(atPath: dest.path), fm.fileExists(atPath: library.path) else { return }
        do {
            try fm.createDirectory(at: accountDir(key), withIntermediateDirectories: true)
            try fm.moveItem(at: library, to: dest)
        } catch {
            // 迁移失败不致命：下次激活 / 扫描再试。
        }
    }

    static func safeKey(_ key: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let scalars = key.unicodeScalars.map { allowed.contains($0) ? Character(String($0)) : "_" }
        return String(scalars)
    }

    static func accountDir(_ key: String) -> URL {
        accountsDir.appendingPathComponent(safeKey(key), isDirectory: true)
    }

    static func metaDir(_ key: String) -> URL {
        accountDir(key).appendingPathComponent("meta", isDirectory: true)
    }

    static func coverDir(_ key: String) -> URL {
        accountDir(key).appendingPathComponent("cover", isDirectory: true)
    }

    static func audioDir(_ key: String) -> URL {
        accountDir(key).appendingPathComponent("audio", isDirectory: true)
    }

    static func chosenLyricsFile(_ key: String) -> URL {
        accountDir(key).appendingPathComponent("chosen_lyrics.json")
    }

    static func offsetsFile(_ key: String) -> URL {
        accountDir(key).appendingPathComponent("lyric_offsets.json")
    }

    static func ensureAccountDirs(_ key: String) {
        for dir in [accountDir(key), metaDir(key), coverDir(key), audioDir(key)] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    static func safeFileStem(_ id: String) -> String {
        safeKey(id)
    }

    /// 目录统计（可过滤扩展名；可安全在后台线程调用；支持 Task 取消）。
    /// 供 refreshCacheStats 在后台枚举 cover / meta / audio，避免点设置 / 缓存完成时主线程扫上千文件。
    static func fileStats(in dir: URL, extensions: Set<String>? = nil) -> (files: Int, bytes: Int64) {
        guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                     options: [.skipsHiddenFiles]) else { return (0, 0) }
        var files = 0
        var bytes: Int64 = 0
        for case let url as URL in en {
            if Task.isCancelled { break }
            guard let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  v.isRegularFile == true else { continue }
            if let exts = extensions, !exts.contains(url.pathExtension.lowercased()) { continue }
            files += 1
            bytes += Int64(v.fileSize ?? 0)
        }
        return (files, bytes)
    }

    /// 目录占用（字节 + 文件数）。
    static func dirUsage(_ dir: URL) -> (bytes: Int64, files: Int) {
        guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                     options: [.skipsHiddenFiles]) else { return (0, 0) }
        var bytes: Int64 = 0
        var files = 0
        for case let url as URL in en {
            guard let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  v.isRegularFile == true else { continue }
            bytes += Int64(v.fileSize ?? 0)
            files += 1
        }
        return (bytes, files)
    }

    static func fileSize(_ url: URL) -> Int64 {
        (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func exists(_ url: URL) -> Bool {
        fm.fileExists(atPath: url.path)
    }
}

enum StoreIO {
    static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, to url: URL) {
        let dir = url.deletingLastPathComponent()
        try? AppPaths.fm.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func saveData(_ data: Data, to url: URL) {
        let dir = url.deletingLastPathComponent()
        try? AppPaths.fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static func loadData(_ url: URL) -> Data? {
        try? Data(contentsOf: url)
    }
}

struct PersistedAccount: Codable {
    var key: String = ""
    var label: String = ""
}

struct PersistedFavorites: Codable {
    var owner: String = ""
    var favorites: [FavoriteItem] = []
    var favoriteRemoved: [FavoriteTombstone] = []
}

struct PersistedDeleted: Codable {
    var owner: String = ""
    var events: [DeletedEvent] = []
}

// MARK: - Diagnostics log

@MainActor
enum DiagLog {
    static var enabled = true
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static func log(_ tag: String, _ message: String) {
        guard enabled else { return }
        let line = "[\(formatter.string(from: Date()))] [\(tag)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: AppPaths.logsDir, withIntermediateDirectories: true)
        rotateIfNeeded()
        if let handle = try? FileHandle(forWritingTo: AppPaths.logFile) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: AppPaths.logFile, options: .atomic)
        }
    }

    private static func rotateIfNeeded() {
        let fm = FileManager.default
        let size = AppPaths.fileSize(AppPaths.logFile)
        if size > 2 * 1024 * 1024 {
            try? fm.removeItem(at: AppPaths.logRotated)
            try? fm.moveItem(at: AppPaths.logFile, to: AppPaths.logRotated)
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: AppPaths.logFile)
        try? FileManager.default.removeItem(at: AppPaths.logRotated)
    }

    static func export() -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: AppPaths.diagnosticsDir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let name = "云盘音乐-诊断日志-\(f.string(from: Date())).log"
        let dest = AppPaths.diagnosticsDir.appendingPathComponent(name)
        var combined = Data()
        for url in [AppPaths.logRotated, AppPaths.logFile] {
            if let d = try? Data(contentsOf: url) { combined.append(d) }
        }
        let header = "云盘音乐 iOS 诊断日志\n共 \(combined.count) 字节（不含 Cookie / 密码）\n\n"
        var data = Data(header.utf8)
        data.append(combined)
        do {
            try data.write(to: dest, options: .atomic)
            return dest
        } catch {
            return nil
        }
    }
}
