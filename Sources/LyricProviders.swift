import Foundation

struct LyricSearchResult: Identifiable, Hashable {
    let id = UUID()
    let source: String
    let title: String
    let artist: String
    let lyric: String
    let endTime: Double
    /// 平台给出的真实歌曲时长（秒）。LRCLIB / 网易云 / QQ / 酷狗 能拿到时都有；
    /// 旧版本只有 LRCLIB 填了它 —— 2.3.5 起四个来源都尽量填，用于「时长」综合打分。
    let duration: Double?

    static func == (lhs: LyricSearchResult, rhs: LyricSearchResult) -> Bool {
        lhs.source == rhs.source && lhs.title == rhs.title && lhs.artist == rhs.artist && lhs.lyric == rhs.lyric
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(source)
        hasher.combine(title)
        hasher.combine(artist)
        hasher.combine(lyric)
    }
}

struct LyricBestMatch {
    let result: LyricSearchResult
    let score: LyricMatchLogic.Score
}

/// 自动歌词 / 换歌词的在线来源：网易云、LRCLIB、QQ 音乐、酷狗。
///
/// 2.3.5：
/// - 4 个来源仍并发，但**每个来源内部的多个候选歌词并发抓取**（以前网易云 5 个、QQ 3 个、酷狗 3 个串行）；
/// - 结果不再只按时长排：统一用 LyricMatchLogic 做 **歌名 / 歌手 / 版本 / 真实时长** 综合打分；
/// - 自动匹配先查“歌手+歌名”，综合分弱/歌手或歌名不吻合时再并发补齐“仅歌名 / 去 Live 等版本词 / 仅基础歌名”
///   候选后重排；仍优先选最吻合的一版，不轻易放弃；
/// - 同一 query 短时缓存 3 分钟，重开换歌词更快。
enum LyricProviders {

    private static let ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 14
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    private static func encodeQuery(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func fetchData(_ urlString: String, referer: String,
                                  cookie: String? = nil, timeout: TimeInterval = 6) async -> Data? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        if let cookie { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (data, resp) = try? await session.data(for: req) else { return nil }
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        return data
    }

    private static func fetchText(_ urlString: String, referer: String,
                                  cookie: String? = nil, timeout: TimeInterval = 6) async -> String? {
        guard let data = await fetchData(urlString, referer: referer, cookie: cookie, timeout: timeout) else { return nil }
        if let s = String(data: data, encoding: .utf8) { return s }
        if let s = String(data: data, encoding: .utf16) { return s }
        return String(data: data, encoding: .isoLatin1)
    }

    private static func unwrapJSON(_ text: String) -> Any? {
        guard let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }
        let end = text.lastIndex(where: { $0 == "}" || $0 == "]" })
        guard let end, end > start else { return nil }
        let sub = String(text[start...end])
        guard let data = sub.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func htmlUnescape(_ text: String) -> String {
        var s = text
        for (a, b) in [("&apos;", "'"), ("&#39;", "'"), ("&quot;", "\""), ("&amp;", "&"),
                       ("&lt;", "<"), ("&gt;", ">"), ("&#10;", "\n"), ("&#13;", ""), ("&nbsp;", " ")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        return s
    }

    private static func decodeMaybeBase64(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("["), trimmed.contains(":") { return htmlUnescape(trimmed) }
        if let data = Data(base64Encoded: trimmed, options: [.ignoreUnknownCharacters]),
           let decoded = String(data: data, encoding: .utf8), decoded.contains("[") {
            return htmlUnescape(decoded)
        }
        return htmlUnescape(trimmed)
    }

    private static func makeResult(source: String, title: String, artist: String,
                                   lyric: String, duration: Double? = nil) -> LyricSearchResult? {
        let text = lyric.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LyricsLogic.usable(text) else { return nil }
        return LyricSearchResult(source: source, title: title, artist: artist, lyric: text,
                                 endTime: LyricsLogic.lastTime(lrc: text), duration: duration)
    }

    /// 各平台时长单位不统一：大数按毫秒 → 秒；只接受合理范围（5s...2h），避免把“歌词结尾时间”误当真实时长。
    private static func normalizedDuration(_ raw: Double?, millisecondsHint: Bool) -> Double? {
        guard let raw, raw.isFinite, raw > 0 else { return nil }
        let seconds = (millisecondsHint || raw > 10_000) ? raw / 1000.0 : raw
        guard seconds >= 5, seconds <= 7200 else { return nil }
        return seconds
    }

    private static func number(_ value: Any?) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    // MARK: - Providers

    private static func searchNetEase(query: String) async -> [LyricSearchResult] {
        let url = "https://music.163.com/api/search/get?s=\(encodeQuery(query))&type=1&limit=5&offset=0"
        guard let text = await fetchText(url, referer: "https://music.163.com/", cookie: "appver=2.9.7"),
              let root = unwrapJSON(text) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else { return [] }
        var ids: [(Int64, String, String, Double?)] = []
        for song in songs.prefix(5) {
            guard let sid = (song["id"] as? NSNumber)?.int64Value else { continue }
            let name = (song["name"] as? String) ?? ""
            let artists = (song["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            let artist = artists.joined(separator: "/")
            let rawDur = number(song["duration"]) ?? number(song["dt"])
            let dur = normalizedDuration(rawDur, millisecondsHint: true)
            ids.append((sid, name, artist, dur))
        }
        var indexed: [(Int, LyricSearchResult)] = []
        await withTaskGroup(of: (Int, LyricSearchResult?).self) { group in
            for (index, item) in ids.enumerated() {
                group.addTask {
                    let url2 = "https://music.163.com/api/song/lyric?id=\(item.0)&lv=1&kv=1&tv=-1"
                    guard let body = await fetchText(url2, referer: "https://music.163.com/", cookie: "appver=2.9.7"),
                          let obj = unwrapJSON(body) as? [String: Any],
                          let lrc = obj["lrc"] as? [String: Any],
                          let lyric = lrc["lyric"] as? String, !lyric.isEmpty else { return (index, nil) }
                    return (index, makeResult(source: "网易云", title: item.1, artist: item.2,
                                              lyric: lyric, duration: item.3))
                }
            }
            for await (index, result) in group {
                if let result { indexed.append((index, result)) }
            }
        }
        return indexed.sorted { $0.0 < $1.0 }.map { $0.1 }
    }

    private static func searchLRCLIB(title: String, artist: String) async -> [LyricSearchResult] {
        let cleanArtist = artist == "未知歌手" ? "" : artist
        let url = "https://lrclib.net/api/search?track_name=\(encodeQuery(title))&artist_name=\(encodeQuery(cleanArtist))"
        guard let text = await fetchText(url, referer: "https://lrclib.net/"),
              let arr = unwrapJSON(text) as? [[String: Any]] else { return [] }
        var out: [LyricSearchResult] = []
        for item in arr.prefix(8) {
            let synced = (item["syncedLyrics"] as? String) ?? ""
            let name = (item["trackName"] as? String) ?? title
            let artistName = (item["artistName"] as? String) ?? artist
            let dur = normalizedDuration(number(item["duration"]), millisecondsHint: false)
            if let r = makeResult(source: "LRCLIB", title: name, artist: artistName, lyric: synced, duration: dur) {
                out.append(r)
            }
        }
        return out
    }

    private static func searchQQ(query: String) async -> [LyricSearchResult] {
        let url = "https://c.y.qq.com/soso/fcgi-bin/client_search_cp?format=json&p=1&n=3&w=\(encodeQuery(query))&cr=1"
        guard let text = await fetchText(url, referer: "https://y.qq.com/"),
              let root = unwrapJSON(text) as? [String: Any],
              let data = root["data"] as? [String: Any],
              let song = data["song"] as? [String: Any],
              let list = song["list"] as? [[String: Any]] else { return [] }
        var jobs: [(String, String, String, Double?)] = []
        for item in list.prefix(3) {
            let mid = (item["songmid"] as? String) ?? ""
            if mid.isEmpty { continue }
            let name = (item["songname"] as? String) ?? ""
            let singers = (item["singer"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            let artist = singers.joined(separator: "/")
            let dur = normalizedDuration(number(item["interval"]), millisecondsHint: false)
            jobs.append((mid, name, artist, dur))
        }
        var indexed: [(Int, LyricSearchResult)] = []
        await withTaskGroup(of: (Int, LyricSearchResult?).self) { group in
            for (index, job) in jobs.enumerated() {
                group.addTask {
                    let lurl = "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=\(job.0)&format=json&nobase64=1&g_tk=5381"
                    guard let body = await fetchText(lurl, referer: "https://y.qq.com/"),
                          let obj = unwrapJSON(body) as? [String: Any],
                          let raw = obj["lyric"] as? String else { return (index, nil) }
                    let lyric = decodeMaybeBase64(raw)
                    return (index, makeResult(source: "QQ音乐", title: job.1, artist: job.2,
                                              lyric: lyric, duration: job.3))
                }
            }
            for await (index, result) in group {
                if let result { indexed.append((index, result)) }
            }
        }
        return indexed.sorted { $0.0 < $1.0 }.map { $0.1 }
    }

    private static func searchKugou(query: String) async -> [LyricSearchResult] {
        let url = "https://krcs.kugou.com/search?ver=1&man=yes&client=mobi&keyword=\(encodeQuery(query))"
        guard let text = await fetchText(url, referer: "https://www.kugou.com/"),
              let root = unwrapJSON(text) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]] else { return [] }
        var jobs: [(String, String, String, String, Double?)] = []
        for item in candidates.prefix(3) {
            let cid = (item["id"] as? String) ?? ""
            let key = (item["accesskey"] as? String) ?? ""
            if cid.isEmpty || key.isEmpty { continue }
            let name = (item["song"] as? String) ?? ""
            let artist = (item["singer"] as? String) ?? ""
            let dur = normalizedDuration(number(item["duration"]), millisecondsHint: true)
            jobs.append((cid, key, name, artist, dur))
        }
        var indexed: [(Int, LyricSearchResult)] = []
        await withTaskGroup(of: (Int, LyricSearchResult?).self) { group in
            for (index, job) in jobs.enumerated() {
                group.addTask {
                    let lurl = "https://lyrics.kugou.com/download?ver=1&client=pc&id=\(encodeQuery(job.0))&accesskey=\(encodeQuery(job.1))&fmt=lrc&charset=utf8"
                    guard let body = await fetchText(lurl, referer: "https://www.kugou.com/"),
                          let obj = unwrapJSON(body) as? [String: Any],
                          let content = obj["content"] as? String else { return (index, nil) }
                    let lyric = decodeMaybeBase64(content)
                    return (index, makeResult(source: "酷狗", title: job.2, artist: job.3,
                                              lyric: lyric, duration: job.4))
                }
            }
            for await (index, result) in group {
                if let result { indexed.append((index, result)) }
            }
        }
        return indexed.sorted { $0.0 < $1.0 }.map { $0.1 }
    }

    // MARK: - Candidate cache（3 分钟）

    private final class CandidateCache: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [String: (at: Date, items: [LyricSearchResult])] = [:]

        func get(_ key: String) -> [LyricSearchResult]? {
            lock.lock(); defer { lock.unlock() }
            guard let e = entries[key], Date().timeIntervalSince(e.at) < 180 else { return nil }
            return e.items
        }

        func set(_ key: String, _ items: [LyricSearchResult]) {
            lock.lock(); defer { lock.unlock() }
            if entries.count > 24 {
                let sorted = entries.sorted { $0.value.at < $1.value.at }
                for e in sorted.prefix(max(0, entries.count - 18)) { entries.removeValue(forKey: e.key) }
            }
            entries[key] = (Date(), items)
        }
    }

    private static let candidateCache = CandidateCache()

    private static func cacheKey(query: String, title: String, artist: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() + "|"
            + title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() + "|"
            + artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 四来源并发抓候选（每来源内部候选歌词也并发）；不含打分 / 去重。
    private static func collectCandidates(query: String, lrTitle: String, lrArtist: String) async -> [LyricSearchResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let key = cacheKey(query: q, title: lrTitle, artist: lrArtist)
        if let hit = candidateCache.get(key) { return hit }
        async let netease = searchNetEase(query: q)
        async let lrclib = searchLRCLIB(title: lrTitle, artist: lrArtist)
        async let qq = searchQQ(query: q)
        async let kugou = searchKugou(query: q)
        let all = await [netease, lrclib, qq, kugou].flatMap { $0 }
        candidateCache.set(key, all)
        return all
    }

    // MARK: - Ranking

    private struct Ranked {
        let item: LyricSearchResult
        let score: LyricMatchLogic.Score
        let order: Int
    }

    private static func rank(_ raw: [LyricSearchResult], targetTitle: String, targetArtist: String,
                             targetDuration: Double) -> [Ranked] {
        var bestByKey: [String: Ranked] = [:]
        var order = 0
        for item in raw {
            let score = LyricMatchLogic.score(
                targetTitle: targetTitle, targetArtist: targetArtist, targetDuration: targetDuration,
                candidateTitle: item.title, candidateArtist: item.artist,
                candidateDuration: item.duration, candidateEndTime: item.endTime)
            let key = LyricMatchLogic.lyricTextKey(item.lyric)
            let ranked = Ranked(item: item, score: score, order: order)
            order += 1
            if let existing = bestByKey[key], existing.score.total >= score.total { continue }
            bestByKey[key] = ranked
        }
        return bestByKey.values.sorted { a, b in
            if abs(a.score.total - b.score.total) > 0.0005 { return a.score.total > b.score.total }
            if targetDuration > 1 {
                let da = abs((a.item.duration ?? a.item.endTime) - targetDuration)
                let db = abs((b.item.duration ?? b.item.endTime) - targetDuration)
                if abs(da - db) > 0.01 { return da < db }
            }
            return a.order < b.order
        }
    }

    // MARK: - Public

    /// 手动“换歌词”：多来源并发搜索（每来源内候选也并发）→ 去重 → 歌名/歌手/版本/真实时长综合排序。
    static func searchAll(query: String, title: String, artist: String, duration: Double) async -> [LyricSearchResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = await collectCandidates(query: q, lrTitle: t.isEmpty ? q : t, lrArtist: a)
        let ranked = rank(raw, targetTitle: t.isEmpty ? q : t, targetArtist: a, targetDuration: duration)
        return Array(ranked.prefix(24).map { $0.item })
    }

    /// 自动歌词：先用「歌手+歌名」；综合分弱（歌名/歌手不吻合或整体偏低）时，再并发补齐
    /// 「仅歌名」「去 Live/现场版 等版本词」「仅基础歌名」候选，重新综合排序后取最吻合一版。
    /// 与 Android 一样：即使都对不完美也返回最高分的一版，用户仍可在换歌词里手动纠正。
    static func fetchBest(title: String, artist: String, duration: Double) async -> LyricBestMatch? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasArtist = !cleanArtist.isEmpty && cleanArtist != "未知歌手"
        let targetArtist = hasArtist ? cleanArtist : ""
        let q1 = hasArtist ? "\(cleanArtist) \(cleanTitle)" : cleanTitle

        var pool = await collectCandidates(query: q1, lrTitle: cleanTitle, lrArtist: targetArtist)
        var ranked = rank(pool, targetTitle: cleanTitle, targetArtist: targetArtist, targetDuration: duration)
        let first = ranked.first
        let weak = first == nil || first!.score.total < 0.70 || first!.score.artist < 0.55 || first!.score.title < 0.75

        if weak {
            var queries: [(String, String, String)] = []
            var seen = Set<String>([q1.lowercased()])
            if hasArtist {
                let q = cleanTitle
                if seen.insert(q.lowercased()).inserted { queries.append((q, cleanTitle, cleanArtist)) }
            }
            let base = SongName.versionBase(cleanTitle)
            if base != cleanTitle, !base.isEmpty {
                let q = hasArtist ? "\(cleanArtist) \(base)" : base
                if seen.insert(q.lowercased()).inserted { queries.append((q, base, targetArtist)) }
                if hasArtist, seen.insert(base.lowercased()).inserted { queries.append((base, base, targetArtist)) }
            }
            if !queries.isEmpty {
                let extra = await withTaskGroup(of: [LyricSearchResult].self) { group in
                    for q in queries {
                        group.addTask { await collectCandidates(query: q.0, lrTitle: q.1, lrArtist: q.2) }
                    }
                    var all: [LyricSearchResult] = []
                    for await part in group { all.append(contentsOf: part) }
                    return all
                }
                pool.append(contentsOf: extra)
                ranked = rank(pool, targetTitle: cleanTitle, targetArtist: targetArtist, targetDuration: duration)
            }
        }
        guard let best = ranked.first else { return nil }
        return LyricBestMatch(result: best.item, score: best.score)
    }
}
