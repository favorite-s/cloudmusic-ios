import Foundation

// MARK: - Song / library

/// 云盘里的一首歌。`id` 为天翼云盘 fileId；`name` 为云盘原始文件名。
struct Song: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var size: Int64
    /// 联网纠正后的歌手/歌名（可选，为空时按文件名拆分）。
    var artist: String? = nil
    var title: String? = nil

    var fileExtension: String { (name as NSString).pathExtension.lowercased() }
}

/// 支持在 iOS（AVPlayer）里直接播放的格式。
enum AudioSupport {
    static let extensions: Set<String> = [
        "mp3", "flac", "m4a", "aac", "wav", "aif", "aiff", "alac", "caf"
    ]

    static func isSupported(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return extensions.contains(ext)
    }
}

// MARK: - Shared sync entities (schema matches Android 9.13+/PC v2)

/// `favorites[]` item in `云盘音乐收藏名单-*.json`.
struct FavoriteItem: Codable, Hashable {
    var songId: String?
    var name: String
    var size: Int64
    var addedAt: Int64

    enum CodingKeys: String, CodingKey {
        case songId = "id"
        case name
        case fileName
        case size
        case addedAt
    }

    init(songId: String?, name: String, size: Int64, addedAt: Int64) {
        self.songId = songId
        self.name = name
        self.size = size
        self.addedAt = addedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try? c.decode(FlexibleString.self, forKey: .songId) {
            songId = v.value
        } else {
            songId = nil
        }
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        if name.isEmpty { name = (try? c.decode(String.self, forKey: .fileName)) ?? "" }
        size = (try? c.decode(Int64.self, forKey: .size)) ?? 0
        addedAt = (try? c.decode(Int64.self, forKey: .addedAt)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let songId, !songId.isEmpty { try c.encode(songId, forKey: .songId) }
        try c.encode(name, forKey: .name)
        try c.encode(size, forKey: .size)
        try c.encode(addedAt, forKey: .addedAt)
    }

    /// v2 key rule: id if present, else name.
    var key: String {
        if let songId, !songId.isEmpty { return "i:\(songId)" }
        return "n:\(name)"
    }
}

/// `favoriteRemoved[]` tombstone (v2).
struct FavoriteTombstone: Codable, Hashable {
    var songId: String?
    var name: String
    var size: Int64
    var removedAt: Int64

    enum CodingKeys: String, CodingKey {
        case songId = "id"
        case name
        case size
        case removedAt
    }

    init(songId: String?, name: String, size: Int64, removedAt: Int64) {
        self.songId = songId
        self.name = name
        self.size = size
        self.removedAt = removedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try? c.decode(FlexibleString.self, forKey: .songId) {
            songId = v.value
        } else {
            songId = nil
        }
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        size = (try? c.decode(Int64.self, forKey: .size)) ?? 0
        removedAt = (try? c.decode(Int64.self, forKey: .removedAt)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let songId, !songId.isEmpty { try c.encode(songId, forKey: .songId) }
        try c.encode(name, forKey: .name)
        try c.encode(size, forKey: .size)
        try c.encode(removedAt, forKey: .removedAt)
    }

    var key: String {
        if let songId, !songId.isEmpty { return "i:\(songId)" }
        return "n:\(name)"
    }
}

/// `deleted[]` tombstone: either a deletion (`deletedAt`) or a restoration (`restoredAt`).
struct DeletedEvent: Codable, Hashable {
    var songId: String?
    var name: String
    var size: Int64
    var deletedAt: Int64?
    var restoredAt: Int64?

    init(songId: String?, name: String, size: Int64, deletedAt: Int64? = nil, restoredAt: Int64? = nil) {
        self.songId = songId
        self.name = name
        self.size = size
        self.deletedAt = deletedAt
        self.restoredAt = restoredAt
    }

    enum CodingKeys: String, CodingKey {
        case songId = "id"
        case name
        case size
        case deletedAt
        case restoredAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try? c.decode(FlexibleString.self, forKey: .songId) {
            songId = v.value
        } else {
            songId = nil
        }
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        size = (try? c.decode(Int64.self, forKey: .size)) ?? 0
        deletedAt = try? c.decode(Int64.self, forKey: .deletedAt)
        restoredAt = try? c.decode(Int64.self, forKey: .restoredAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let songId, !songId.isEmpty { try c.encode(songId, forKey: .songId) }
        try c.encode(name, forKey: .name)
        try c.encode(size, forKey: .size)
        if let deletedAt { try c.encode(deletedAt, forKey: .deletedAt) }
        if let restoredAt { try c.encode(restoredAt, forKey: .restoredAt) }
    }

    var key: String {
        if let songId, !songId.isEmpty { return "i:\(songId)" }
        return "n:\(size):\(name)"
    }

    var at: Int64 {
        max(deletedAt ?? Int64.min, restoredAt ?? Int64.min)
    }

    /// 同一时刻删除优先。
    var isDeleted: Bool {
        guard let d = deletedAt else { return false }
        if let r = restoredAt { return d >= r }
        return true
    }

    /// 同一 key 的事件胜者：较新者胜，相同时间删除优先。
    static func newer(_ a: DeletedEvent, _ b: DeletedEvent?) -> Bool {
        guard let b else { return true }
        if a.at != b.at { return a.at > b.at }
        return a.isDeleted && !b.isDeleted
    }
}

struct LyricRecord: Codable, Hashable {
    var id: String
    var text: String
    var updatedAt: Int64
}

struct OffsetRecord: Codable, Hashable {
    var id: String
    var offset: Int
    var updatedAt: Int64
}

/// 设备级歌词层（已下载的云盘歌曲 / 本机导入音频）：
/// chosen 优先，其次 auto；offset 归零 / 调整也在这里。不跟账号走，退出换号仍在。
struct DeviceLyricsState: Codable {
    var chosen: [String: LyricRecord] = [:]
    var auto: [String: LyricRecord] = [:]
    var offsets: [String: OffsetRecord] = [:]

    enum CodingKeys: String, CodingKey { case chosen, auto, offsets }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chosen = (try? c.decode([String: LyricRecord].self, forKey: .chosen)) ?? [:]
        auto = (try? c.decode([String: LyricRecord].self, forKey: .auto)) ?? [:]
        offsets = (try? c.decode([String: OffsetRecord].self, forKey: .offsets)) ?? [:]
    }
}

// MARK: - Local device state

struct RecentItem: Codable, Hashable, Identifiable {
    var songId: String
    var name: String
    var size: Int64
    var at: Int64
    var id: String { songId }
}

enum DownloadState: String, Codable {
    case queued, downloading, paused, done, failed
}

struct DownloadRecord: Codable, Hashable, Identifiable {
    var songId: String
    var name: String
    var size: Int64
    var state: DownloadState
    var received: Int64
    var updatedAt: Int64
    var error: String?
    /// 手动下载在“文件”App 可见目录里的文件名（不含目录）。
    var fileName: String?
    var id: String { songId }
}

struct PlaybackSnapshot: Codable {
    var songId: String?
    var songName: String?
    var position: Double = 0
    var mode: Int = 0
    var updatedAt: Int64 = 0
}

// MARK: - Settings

enum ThemeMode: String, Codable, CaseIterable {
    case system, dark, light
}

enum PlayMode: Int, Codable, CaseIterable {
    case order = 0
    case shuffle = 1
    case one = 2
}

struct AppSettings: Codable, Equatable {
    var showHints: Bool = true
    var autoOrganize: Bool = true
    /// 2.3.7 三端统一默认值：合并同名默认开（Android mergeDuplicates 默认 true；PC 已改 true）。
    /// 已保存用户显式设置（包括 false）仍按保存值，不会被覆盖。
    var mergeSameName: Bool = true
    var preload: Bool = true
    var cacheLimitMB: Int = 150
    /// 同步 Toast / 弹窗总开关（设置里显示为「同步提示弹窗」；保留旧字段名兼容已有设置）。
    /// 关闭后自动 / 手动同步的进行中、排队、成功、失败提示都不弹；同步与重试照常。
    var autoSyncToast: Bool = true
    var theme: ThemeMode = .system
    var sortMode: Int = 0
    var lyricColorIndex: Int = 0
    var diagEnabled: Bool = true
    var verboseLog: Bool = false
    /// 局域网在线调试 HTTP 服务（默认开启，可在 设置 → 在线调试 关闭）。
    var debugServerEnabled: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showHints = (try? c.decode(Bool.self, forKey: .showHints)) ?? true
        autoOrganize = (try? c.decode(Bool.self, forKey: .autoOrganize)) ?? true
        mergeSameName = (try? c.decode(Bool.self, forKey: .mergeSameName)) ?? true
        preload = (try? c.decode(Bool.self, forKey: .preload)) ?? true
        cacheLimitMB = (try? c.decode(Int.self, forKey: .cacheLimitMB)) ?? 150
        autoSyncToast = (try? c.decode(Bool.self, forKey: .autoSyncToast)) ?? true
        theme = (try? c.decode(ThemeMode.self, forKey: .theme)) ?? .system
        sortMode = (try? c.decode(Int.self, forKey: .sortMode)) ?? 0
        lyricColorIndex = (try? c.decode(Int.self, forKey: .lyricColorIndex)) ?? 0
        diagEnabled = (try? c.decode(Bool.self, forKey: .diagEnabled)) ?? true
        verboseLog = (try? c.decode(Bool.self, forKey: .verboseLog)) ?? false
        debugServerEnabled = (try? c.decode(Bool.self, forKey: .debugServerEnabled)) ?? true
        if cacheLimitMB < 10 || cacheLimitMB > 4096 { cacheLimitMB = 150 }
        if sortMode < 0 || sortMode > 3 { sortMode = 0 }
    }
}

struct SyncPersistedState: Codable {
    var owner: String = ""
    var dirty: Bool = false
    var syncedOnce: Bool = false
    var lastFile: String = ""
    var lastSyncAt: Int64 = 0
    var lastError: String = ""
    var changedAt: Int64 = 0
}

struct CacheStats: Equatable {
    var lyricFiles: Int = 0
    var lyricBytes: Int64 = 0
    var coverFiles: Int = 0
    var coverBytes: Int64 = 0
    var audioFiles: Int = 0
    var audioBytes: Int64 = 0
    var downloadFiles: Int = 0
    var downloadBytes: Int64 = 0
    var logBytes: Int64 = 0

    var totalBytes: Int64 { lyricBytes + coverBytes + audioBytes + downloadBytes + logBytes }
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

// MARK: - Flexible decoding helpers

struct FlexibleString: Decodable, Hashable {
    let value: String

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            value = s
        } else if let i = try? c.decode(Int64.self) {
            value = String(i)
        } else if let d = try? c.decode(Double.self) {
            value = String(Int64(d))
        } else {
            value = ""
        }
    }
}

struct FlexibleBool: Decodable, Hashable {
    let value: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { value = b }
        else if let i = try? c.decode(Int.self) { value = i != 0 }
        else if let s = try? c.decode(String.self) { value = (s == "1" || s.lowercased() == "true") }
        else { value = false }
    }
}

// MARK: - Human formatting helpers

enum Format {
    static func size(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 MB" }
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024 { return String(format: "%.2f GB", mb / 1024.0) }
        return String(format: "%.1f MB", mb)
    }

    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func cacheSize(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 MB" }
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024 { return String(format: "%.2f GB", mb / 1024.0) }
        if mb >= 10 { return String(format: "%.1f MB", mb) }
        return String(format: "%.2f MB", mb)
    }
}

func nowMillis() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000)
}
