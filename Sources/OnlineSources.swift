import Foundation

/// 用户自己的在线音乐源连接。iOS 目前只支持 LX Music 自定义音源脚本（.js）。
/// 公开默认值始终为空；17 个可用 LX 只作为**一次性用户配置**导入 `online-sources.json`，
/// 之后可编辑 / 停用 / 删除，不是内置源。
struct OnlineSource: Codable, Identifiable, Equatable {
    var id: String = ""
    var name: String = ""
    var type: String = "lx"
    var baseUrl: String = ""
    var token: String = ""
    var gdSource: String = ""
    var enabled: Bool = true

    var isLX: Bool { type == "lx" }
    var trimmedURL: String { baseUrl.trimmingCharacters(in: .whitespacesAndNewlines) }
    var displayType: String { "LX 音源（.js）" }
    var hostLabel: String {
        guard let u = URL(string: trimmedURL), let h = u.host else { return trimmedURL }
        return h
    }
}

struct OnlineSourcesConfig: Codable, Equatable {
    var enabled: Bool = true
    var quality: Int = 0
    var sources: [OnlineSource] = []

    static let empty = OnlineSourcesConfig(enabled: true, quality: 0, sources: [])
    var enabledSources: [OnlineSource] { sources.filter { $0.enabled && $0.isLX && !$0.trimmedURL.isEmpty } }
    var enabledCount: Int { enabledSources.count }
}

struct OnlineSourceTestResult: Identifiable, Equatable {
    let id: String
    let name: String
    let ok: Bool
    let message: String
    let ms: Int
}

struct OnlineSearchTrack: Identifiable, Equatable {
    var key: String
    var name: String
    var artist: String
    var album: String
    var picUrl: String
    var durationMs: Int
    var platform: String
    var platformName: String
    var sourceId: String
    var sourceLabel: String
    var sourceDetail: String
    var qualitySummary: String
    /// 2.3.10：搜索结果显示大小（MB）。原始搜索项带 size 时用真实值；否则按 时长 × 品质码率 估算（sizeEstimated=true，界面显示“约”）。
    var sizeBytes: Int64 = 0
    var sizeEstimated: Bool = false
    /// 搜索返回的原始音乐信息（给 musicUrl 的 musicInfo，JSON 字符串保存避免 Any 不能 Equatable/Codable）。
    var musicInfoJSON: String
    var id: String { key }
    var durationLabel: String {
        guard durationMs > 0 else { return "" }
        let s = durationMs / 1000
        return String(format: "%d:%02d", s / 60, s % 60)
    }
    var sizeLabel: String {
        guard sizeBytes > 0 else { return "" }
        let mb = Double(sizeBytes) / 1_048_576.0
        if mb >= 100 { return String(format: "%.0f MB", mb) }
        return String(format: "%.1f MB", mb)
    }
}

struct OnlineResolvedTrack: Equatable {
    var url: URL
    var format: String
    var bitrate: Int
    var qualityLabel: String
    var referer: String
}

struct OnlineSearchOutcome {
    var tracks: [OnlineSearchTrack]
    var errors: [String]
}

/// 2.3.10：聚合搜索的增量进度（每完成一个 provider 回传一次；UI 先到先显示，不再等最慢的源）。
struct OnlineSearchProgress {
    var tracks: [OnlineSearchTrack]
    var errors: [String]
    var completed: Int
    var total: Int
}

enum OnlineSheet: String, Identifiable, Equatable {
    case search
    case sources
    var id: String { rawValue }
}

// MARK: - Store (user config + one-time user import)

enum OnlineSourcesStore {
    static func load() -> OnlineSourcesConfig {
        if let saved = StoreIO.load(OnlineSourcesConfig.self, from: AppPaths.onlineSources) {
            return saved
        }
        // 首次从 2.2.x 升级 / 新装：把 17 个可用 LX 作为**用户配置**一次性写入。
        // 代码里的默认值仍为 empty；写出的文件就是用户可自由删改的 online-sources.json。
        // 用户之后即使删除全部源，文件仍在（空 sources），不会再次导入。
        let seeded = loadSeedSources()
        let cfg = OnlineSourcesConfig(enabled: true, quality: 0, sources: seeded)
        StoreIO.save(cfg, to: AppPaths.onlineSources)
        return cfg
    }

    static func save(_ cfg: OnlineSourcesConfig) {
        StoreIO.save(cfg, to: AppPaths.onlineSources)
    }

    /// 只读内置资源文件中的种子列表（用于首次导入用户配置；不是 OnlineSourcesConfig 的默认值）。
    static func loadSeedSources() -> [OnlineSource] {
        var urls: [URL] = []
        if let u = Bundle.main.url(forResource: "lx-sources-seed", withExtension: "json") { urls.append(u) }
        if let u = Bundle.main.url(forResource: "lx-sources-seed", withExtension: "json", subdirectory: "Resources") { urls.append(u) }
        for u in urls {
            if let data = try? Data(contentsOf: u),
               let list = try? JSONDecoder().decode([OnlineSource].self, from: data) {
                return list.filter {
                    $0.type == "lx" && !$0.trimmedURL.isEmpty
                        && $0.id != "lx-ikun" && $0.id != "lx-sixyin"
                }
            }
        }
        return []
    }
}

// MARK: - Shared LX helpers (mirror PC onlineLx.js semantics)

enum OnlineLxSupport {
    static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"
    static let apiVersion = "2.0.0"
    static let maxScriptBytes = 4 * 1024 * 1024
    static let maxSearchResults = 24
    static let maxResolveScripts = 8
    static let maxSearchTotal = 80

    static let platformNames: [String: String] = [
        "wy": "网易云音乐", "tx": "QQ音乐", "kw": "酷我音乐", "kg": "酷狗音乐",
        "mg": "咪咕音乐", "qs": "汽水音乐"
    ]

    static func platformName(_ p: String) -> String { platformNames[p] ?? p }

    static func normalizeQualityList(_ available: [String], qualityMode: Int) -> [String] {
        let orders: [Int: [String]] = [
            0: ["flac24bit", "flac", "hires", "master", "atmos_plus", "atmos", "320k", "128k"],
            1: ["320k", "flac", "flac24bit", "hires", "128k"],
            2: ["128k", "320k", "flac", "flac24bit"]
        ]
        let wanted = orders[qualityMode] ?? orders[0]!
        var picked = wanted.filter { available.contains($0) }
        for q in available where !picked.contains(q) { picked.append(q) }
        return picked
    }

    static func formatOfQuality(_ q: String) -> String {
        if q.range(of: "flac", options: .caseInsensitive) != nil { return "flac" }
        if q.range(of: "master|hires|atmos", options: .regularExpression) != nil { return "flac" }
        return "mp3"
    }

    static func bitrateOfQuality(_ q: String) -> Int {
        if let r = q.range(of: "([0-9]{2,3})k", options: .regularExpression) {
            return Int(q[r].dropLast()) ?? 128
        }
        if q.range(of: "flac|hires|master|atmos", options: .regularExpression) != nil { return 999 }
        return 128
    }

    static func formatFromContentType(_ contentType: String, url: URL, fallback: String) -> String {
        let ct = contentType.lowercased()
        if ct.contains("flac") { return "flac" }
        if ct.contains("mpeg") || ct.contains("mp3") { return "mp3" }
        if ct.contains("mp4") || ct.contains("m4a") || ct.contains("aac") { return "m4a" }
        if ct.contains("ogg") { return "ogg" }
        if ct.contains("wav") { return "wav" }
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "flac", "mp3", "m4a", "ogg", "opus", "wav": return ext
        case "mp4", "aac": return "m4a"
        default: return fallback
        }
    }

    static func parseIntervalMs(_ raw: Any?) -> Int {
        if let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            let d = n.doubleValue
            if d.isFinite, d > 0 { return d > 10000 ? Int(d.rounded()) : Int((d * 1000).rounded()) }
        }
        let s = String(describing: raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return 0 }
        if let n = Int(s) { return n * 1000 }
        let parts = s.split(separator: ":").map { Int($0) ?? 0 }
        if parts.count == 2 { return (parts[0] * 60 + parts[1]) * 1000 }
        if parts.count == 3 { return (parts[0] * 3600 + parts[1] * 60 + parts[2]) * 1000 }
        return 0
    }

    static func artistText(_ raw: Any?) -> String {
        if let arr = raw as? [Any] {
            return arr.compactMap { item -> String? in
                if let s = item as? String { return s }
                if let d = item as? [String: Any] { return (d["name"] as? String) ?? (d["singer"] as? String) }
                return nil
            }.filter { !$0.isEmpty }.joined(separator: " / ")
        }
        if let d = raw as? [String: Any] { return (d["name"] as? String) ?? (d["singer"] as? String) ?? "" }
        return raw == nil || raw is NSNull ? "" : String(describing: raw!)
    }

    static func extractURL(_ raw: Any?) -> String {
        if let s = raw as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let d = raw as? [String: Any] {
            for k in ["url", "musicUrl", "playUrl", "src"] {
                if let s = d[k] as? String, !s.isEmpty { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
            }
            if let nested = d["data"] { return extractURL(nested) }
        }
        return ""
    }

    static func looksLikeJSON(_ text: String) -> Bool {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = s.first, let last = s.last else { return false }
        return (first == "{" && last == "}") || (first == "[" && last == "]")
            || (first == "\"" && last == "\"" && s.count >= 2)
    }

    static func jsString(_ s: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [s], options: []),
           let out = String(data: data, encoding: .utf8), out.count >= 2 {
            return String(out.dropFirst().dropLast())
        }
        return "\"\""
    }
}
