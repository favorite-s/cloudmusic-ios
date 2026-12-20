import Foundation

enum SyncError: LocalizedError {
    case invalidFile(String)

    var errorDescription: String? {
        switch self {
        case .invalidFile(let message): return message
        }
    }
}

/// 云盘根目录 `云盘音乐收藏名单-*.json` 的共享格式（format 1）。
struct SharedSyncFile: Codable {
    var app: String = "云盘音乐"
    var format: Int = 1
    var updatedAt: Int64 = 0
    var note: String = SyncLogic.note
    var favorites: [FavoriteItem] = []
    var favoriteRemoved: [FavoriteTombstone] = []
    var lyrics: [LyricRecord] = []
    var lyricOffsets: [OffsetRecord] = []
    var deleted: [DeletedEvent] = []

    init(favorites: [FavoriteItem] = [], favoriteRemoved: [FavoriteTombstone] = [],
         lyrics: [LyricRecord] = [], offsets: [OffsetRecord] = [], deleted: [DeletedEvent] = [],
         updatedAt: Int64 = nowMillis()) {
        self.updatedAt = updatedAt
        self.favorites = favorites
        self.favoriteRemoved = favoriteRemoved
        self.lyrics = lyrics
        self.lyricOffsets = offsets
        self.deleted = deleted
    }

    enum CodingKeys: String, CodingKey {
        case app, format, updatedAt, note, favorites, list
        case favoriteRemoved, lyrics, lyricOffsets, deleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        app = (try? c.decode(String.self, forKey: .app)) ?? "云盘音乐"
        format = (try? c.decode(Int.self, forKey: .format)) ?? 1
        updatedAt = (try? c.decode(Int64.self, forKey: .updatedAt)) ?? 0
        note = (try? c.decode(String.self, forKey: .note)) ?? SyncLogic.note

        var favs: [FavoriteItem]? = nil
        do {
            if c.contains(.favorites) {
                favs = try c.decode([FavoriteItem].self, forKey: .favorites)
            }
        } catch {
            favs = nil
        }
        if favs == nil {
            do {
                if c.contains(.list) {
                    favs = try c.decode([FavoriteItem].self, forKey: .list)
                }
            } catch {
                favs = nil
            }
        }
        guard let favs else {
            throw SyncError.invalidFile("名单文件缺少可解析的 favorites 数组")
        }
        favorites = favs
        favoriteRemoved = (try? c.decode([FavoriteTombstone].self, forKey: .favoriteRemoved)) ?? []
        lyrics = (try? c.decode([LyricRecord].self, forKey: .lyrics)) ?? []
        lyricOffsets = (try? c.decode([OffsetRecord].self, forKey: .lyricOffsets)) ?? []
        deleted = (try? c.decode([DeletedEvent].self, forKey: .deleted)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(app, forKey: .app)
        try c.encode(format, forKey: .format)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(note, forKey: .note)
        try c.encode(favorites, forKey: .favorites)
        try c.encode(favoriteRemoved, forKey: .favoriteRemoved)
        try c.encode(lyrics, forKey: .lyrics)
        try c.encode(lyricOffsets, forKey: .lyricOffsets)
        try c.encode(deleted, forKey: .deleted)
    }
}

struct SyncLocalState {
    var favorites: [FavoriteItem] = []
    var favoriteRemoved: [FavoriteTombstone] = []
    var lyrics: [LyricRecord] = []
    var offsets: [OffsetRecord] = []
    var deleted: [DeletedEvent] = []
    var dirty: Bool = false
}

struct SyncMergeResult {
    var favorites: [FavoriteItem] = []
    var favoriteRemoved: [FavoriteTombstone] = []
    var lyrics: [LyricRecord] = []
    var offsets: [OffsetRecord] = []
    var deleted: [DeletedEvent] = []

    var needsUpload: Bool = false
    var favoritesChanged: Bool = false
    var removedChanged: Bool = false
    var lyricsChanged: Bool = false
    var offsetsChanged: Bool = false
    var deletedChanged: Bool = false

    var favoriteCount: Int = 0
    var lyricCount: Int = 0
    var offsetCount: Int = 0
    var deletedCount: Int = 0
}

/// 同步标准 v2：merge-first + favoriteRemoved 收藏墓碑 + lyrics/offsets/deleted。
enum SyncLogic {

    static let filePrefix = "云盘音乐收藏名单"
    static let oldFilePrefix = "云音乐收藏名单"
    static let fileSuffix = ".json"
    static let note = "由云盘音乐 App 自动维护的收藏名单，按歌曲文件名/ID 匹配；请勿手动删除此文件。"

    // MARK: - File naming

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return f
    }()

    static func fileName(at date: Date = Date()) -> String {
        "\(filePrefix)-\(stampFormatter.string(from: date))\(fileSuffix)"
    }

    static func isLegacyFileName(_ name: String) -> Bool {
        name.hasPrefix(oldFilePrefix + "-")
    }

    static func isFavoritesFileName(_ name: String) -> Bool {
        let pattern = "^(\(filePrefix)|\(oldFilePrefix))-\\d{8}-\\d{6}-\\d{3}\\.json$"
        guard let re = try? NSRegularExpression(pattern: pattern) else { return false }
        return re.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
    }

    static func makeSharedFile(state: SyncLocalState, updatedAt: Int64 = nowMillis()) -> SharedSyncFile {
        SharedSyncFile(favorites: state.favorites,
                       favoriteRemoved: state.favoriteRemoved,
                       lyrics: state.lyrics,
                       offsets: state.offsets,
                       deleted: state.deleted,
                       updatedAt: updatedAt)
    }

    // MARK: - Per-key selection helpers

    static func favoriteMap(_ items: [FavoriteItem]) -> [String: FavoriteItem] {
        var out: [String: FavoriteItem] = [:]
        for item in items where !item.name.isEmpty || (item.songId?.isEmpty == false) {
            if let current = out[item.key] {
                out[item.key] = strongerFavorite(current, item)
            } else {
                out[item.key] = item
            }
        }
        return out
    }

    private static func strongerFavorite(_ a: FavoriteItem, _ b: FavoriteItem) -> FavoriteItem {
        if a.addedAt != b.addedAt { return a.addedAt > b.addedAt ? a : b }
        if a.size != b.size { return a.size > b.size ? a : b }
        if a.name != b.name { return a.name > b.name ? a : b }
        return (a.songId ?? "") >= (b.songId ?? "") ? a : b
    }

    static func removedMap(_ items: [FavoriteTombstone]) -> [String: FavoriteTombstone] {
        var out: [String: FavoriteTombstone] = [:]
        for item in items where item.removedAt > 0 {
            if let current = out[item.key] {
                out[item.key] = strongerTombstone(current, item)
            } else {
                out[item.key] = item
            }
        }
        return out
    }

    private static func strongerTombstone(_ a: FavoriteTombstone, _ b: FavoriteTombstone) -> FavoriteTombstone {
        if a.removedAt != b.removedAt { return a.removedAt > b.removedAt ? a : b }
        if a.size != b.size { return a.size > b.size ? a : b }
        if a.name != b.name { return a.name > b.name ? a : b }
        return (a.songId ?? "") >= (b.songId ?? "") ? a : b
    }

    static func lyricMap(_ items: [LyricRecord]) -> [String: LyricRecord] {
        var out: [String: LyricRecord] = [:]
        for item in items where !item.id.isEmpty {
            if let cur = out[item.id] {
                if item.updatedAt != cur.updatedAt {
                    out[item.id] = item.updatedAt > cur.updatedAt ? item : cur
                } else {
                    out[item.id] = item.text > cur.text ? item : cur
                }
            } else {
                out[item.id] = item
            }
        }
        return out
    }

    static func offsetMap(_ items: [OffsetRecord]) -> [String: OffsetRecord] {
        var out: [String: OffsetRecord] = [:]
        for item in items where !item.id.isEmpty {
            if let cur = out[item.id] {
                if item.updatedAt != cur.updatedAt {
                    out[item.id] = item.updatedAt > cur.updatedAt ? item : cur
                } else {
                    out[item.id] = item.offset >= cur.offset ? item : cur
                }
            } else {
                out[item.id] = item
            }
        }
        return out
    }

    static func deletedMap(_ items: [DeletedEvent]) -> [String: DeletedEvent] {
        var out: [String: DeletedEvent] = [:]
        for item in items where !item.key.isEmpty {
            if let cur = out[item.key] {
                out[item.key] = strongerDeleted(cur, item)
            } else {
                out[item.key] = item
            }
        }
        return out
    }

    /// 同一 key 的删除/恢复事件：较新者胜，相同时间删除优先。
    private static func strongerDeleted(_ a: DeletedEvent, _ b: DeletedEvent) -> DeletedEvent {
        if a.at != b.at { return a.at > b.at ? a : b }
        if a.isDeleted != b.isDeleted { return a.isDeleted ? a : b }
        if a.size != b.size { return a.size > b.size ? a : b }
        if a.name != b.name { return a.name > b.name ? a : b }
        return a
    }

    // MARK: - Merge (v2)

    static func merge(local: SyncLocalState, remote: SharedSyncFile, hasRemote: Bool, legacy: Bool) -> SyncMergeResult {
        var result = SyncMergeResult()
        let localFav = favoriteMap(local.favorites)
        let remoteFav = favoriteMap(remote.favorites)
        let localRem = removedMap(local.favoriteRemoved)
        let remoteRem = removedMap(remote.favoriteRemoved)

        // 1) 收藏事件合并：较新者胜，相同时间删除优先。
        let allKeys = Set(localFav.keys).union(remoteFav.keys).union(localRem.keys).union(remoteRem.keys)
        var mergedFav: [String: FavoriteItem] = [:]
        var mergedRem: [String: FavoriteTombstone] = [:]
        for key in allKeys {
            let add: FavoriteItem? = {
                switch (localFav[key], remoteFav[key]) {
                case let (l?, r?): return strongerFavorite(l, r)
                case let (l?, nil): return l
                case let (nil, r?): return r
                default: return nil
                }
            }()
            let remove: FavoriteTombstone? = {
                switch (localRem[key], remoteRem[key]) {
                case let (l?, r?): return strongerTombstone(l, r)
                case let (l?, nil): return l
                case let (nil, r?): return r
                default: return nil
                }
            }()
            if let remove, (add == nil || remove.removedAt >= (add?.addedAt ?? 0)) {
                mergedRem[key] = remove
            } else if let add {
                mergedFav[key] = add
            }
        }
        result.favorites = mergedFav.values.sorted { $0.key < $1.key }
        result.favoriteRemoved = mergedRem.values.sorted { $0.key < $1.key }
        result.favoriteCount = result.favorites.count

        // 2) 歌词 / 偏移：updatedAt 较新者胜；同时间不同内容 → 本地较新（需要上传）。
        let localLyrics = lyricMap(local.lyrics)
        let remoteLyrics = lyricMap(remote.lyrics)
        var mergedLyrics = localLyrics
        for (id, r) in remoteLyrics {
            if let l = localLyrics[id] {
                if r.updatedAt > l.updatedAt { mergedLyrics[id] = r }
            } else {
                mergedLyrics[id] = r
            }
        }
        var lyricsNeedUpload = false
        for (id, l) in localLyrics {
            if let r = remoteLyrics[id] {
                if l.updatedAt > r.updatedAt || (l.updatedAt == r.updatedAt && l.text != r.text) {
                    lyricsNeedUpload = true
                }
            } else {
                lyricsNeedUpload = true
            }
        }
        result.lyrics = mergedLyrics.values.sorted { $0.id < $1.id }
        result.lyricCount = result.lyrics.count

        let localOffsets = offsetMap(local.offsets)
        let remoteOffsets = offsetMap(remote.lyricOffsets)
        var mergedOffsets = localOffsets
        for (id, r) in remoteOffsets {
            if let l = localOffsets[id] {
                if r.updatedAt > l.updatedAt { mergedOffsets[id] = r }
            } else {
                mergedOffsets[id] = r
            }
        }
        var offsetsNeedUpload = false
        for (id, l) in localOffsets {
            if let r = remoteOffsets[id] {
                if l.updatedAt > r.updatedAt || (l.updatedAt == r.updatedAt && l.offset != r.offset) {
                    offsetsNeedUpload = true
                }
            } else {
                offsetsNeedUpload = true
            }
        }
        result.offsets = mergedOffsets.values.sorted { $0.id < $1.id }
        result.offsetCount = result.offsets.count

        // 3) 删除/恢复事件。
        let localDeleted = deletedMap(local.deleted)
        let remoteDeleted = deletedMap(remote.deleted)
        var mergedDeleted: [String: DeletedEvent] = [:]
        var deletedNeedUpload = false
        for key in Set(localDeleted.keys).union(remoteDeleted.keys) {
            let l = localDeleted[key]
            let r = remoteDeleted[key]
            let winner: DeletedEvent
            var localWins = false
            if let l, let r {
                if l.at != r.at {
                    localWins = l.at > r.at
                    winner = localWins ? l : r
                } else if l.isDeleted != r.isDeleted {
                    localWins = l.isDeleted
                    winner = localWins ? l : r
                } else if l.name == r.name && l.size == r.size {
                    winner = l
                    localWins = false
                } else {
                    localWins = l.name >= r.name
                    winner = localWins ? l : r
                }
                if localWins && (l.at != r.at || l.isDeleted != r.isDeleted || l.name != r.name || l.size != r.size) {
                    deletedNeedUpload = true
                }
            } else if let l {
                winner = l
                localWins = true
                deletedNeedUpload = true
            } else if let r {
                winner = r
            } else {
                continue
            }
            mergedDeleted[key] = winner
            _ = localWins
        }
        result.deleted = mergedDeleted.values.sorted { $0.key < $1.key }
        result.deletedCount = result.deleted.count

        result.lyricsChanged = mergedLyrics != localLyrics
        result.offsetsChanged = mergedOffsets != localOffsets
        result.deletedChanged = mergedDeleted != localDeleted
        result.favoritesChanged = mergedFav != localFav
        result.removedChanged = mergedRem != localRem

        // 4) 是否需要上传（比较合并结果 vs 远端，不是只看 dirty）。
        let localHasAny = !local.favorites.isEmpty || !local.favoriteRemoved.isEmpty
            || !local.lyrics.isEmpty || !local.offsets.isEmpty || !local.deleted.isEmpty
        let favoritesDiff = mergedFav != remoteFav
        let removedDiff = mergedRem != remoteRem
        if !hasRemote {
            result.needsUpload = localHasAny
        } else {
            result.needsUpload = legacy || local.dirty || favoritesDiff || removedDiff
                || lyricsNeedUpload || offsetsNeedUpload || deletedNeedUpload
        }
        return result
    }

    /// 同一 key 的收藏是否命中（用于界面心形状态）：先看 id，再看文件名。
    /// 收藏记录与曲目是否匹配（三端统一：id 为唯一权威）。
    /// - 有 songId 的收藏：只按 id 匹配；不再用同名+同大小回退，否则会把同名同大小的其他副本
    ///   误判为已收藏（心形、合并代表、组内 max addedAt、排序都会和 Android 不一致）。
    /// - 只有缺 id 的旧收藏/旧墓碑：才回退到 同名 + 同大小（大小缺失时只比名字）。
    static func favoriteMatched(_ favorite: FavoriteItem, song: Song) -> Bool {
        if let fid = favorite.songId, !fid.isEmpty {
            return fid == song.id
        }
        if favorite.name == song.name {
            if favorite.size <= 0 || song.size <= 0 { return true }
            if favorite.size == song.size { return true }
        }
        return false
    }

    static func isSongDeleted(_ song: Song, events: [DeletedEvent]) -> Bool {
        let map = deletedMap(events)
        if let ev = map["i:\(song.id)"] { return ev.isDeleted }
        if let ev = map["n:\(song.size):\(song.name)"] { return ev.isDeleted }
        return false
    }
}
