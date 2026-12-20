import Foundation

struct LyricSearchResult: Identifiable, Hashable {
    let id = UUID()
    let source: String
    let title: String
    let artist: String
    let lyric: String
    let endTime: Double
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

/// 自动歌词 / 换歌词的在线来源：网易云、LRCLIB、QQ 音乐、酷狗。
/// 算法来自 Android PlayerActivity.fetchBestLyric（多来源池 + 按歌曲时长选最吻合的一版）。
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

    // MARK: - Providers

    private static func searchNetEase(query: String) async -> [LyricSearchResult] {
        let url = "https://music.163.com/api/search/get?s=\(encodeQuery(query))&type=1&limit=5&offset=0"
        guard let text = await fetchText(url, referer: "https://music.163.com/", cookie: "appver=2.9.7"),
              let root = unwrapJSON(text) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else { return [] }
        var ids: [(Int64, String, String)] = []
        for song in songs.prefix(5) {
            guard let sid = (song["id"] as? NSNumber)?.int64Value else { continue }
            let name = (song["name"] as? String) ?? ""
            var artist = ""
            if let artists = song["artists"] as? [[String: Any]], let first = artists.first {
                artist = (first["name"] as? String) ?? ""
            }
            ids.append((sid, name, artist))
        }
        var out: [LyricSearchResult] = []
        for item in ids {
            let url2 = "https://music.163.com/api/song/lyric?id=\(item.0)&lv=1&kv=1&tv=-1"
            guard let body = await fetchText(url2, referer: "https://music.163.com/", cookie: "appver=2.9.7"),
                  let obj = unwrapJSON(body) as? [String: Any],
                  let lrc = obj["lrc"] as? [String: Any],
                  let lyric = lrc["lyric"] as? String, !lyric.isEmpty else { continue }
            if let r = makeResult(source: "网易云", title: item.1, artist: item.2, lyric: lyric) {
                out.append(r)
            }
        }
        return out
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
            let dur = (item["duration"] as? NSNumber)?.doubleValue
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
        var out: [LyricSearchResult] = []
        for item in list.prefix(3) {
            let mid = (item["songmid"] as? String) ?? ""
            if mid.isEmpty { continue }
            let name = (item["songname"] as? String) ?? ""
            var artist = ""
            if let singers = item["singer"] as? [[String: Any]], let first = singers.first {
                artist = (first["name"] as? String) ?? ""
            }
            let lurl = "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=\(mid)&format=json&nobase64=1&g_tk=5381"
            guard let body = await fetchText(lurl, referer: "https://y.qq.com/"),
                  let obj = unwrapJSON(body) as? [String: Any],
                  let raw = obj["lyric"] as? String else { continue }
            let lyric = decodeMaybeBase64(raw)
            if let r = makeResult(source: "QQ音乐", title: name, artist: artist, lyric: lyric) {
                out.append(r)
            }
        }
        return out
    }

    private static func searchKugou(query: String) async -> [LyricSearchResult] {
        let url = "https://krcs.kugou.com/search?ver=1&man=yes&client=mobi&keyword=\(encodeQuery(query))"
        guard let text = await fetchText(url, referer: "https://www.kugou.com/"),
              let root = unwrapJSON(text) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]] else { return [] }
        var out: [LyricSearchResult] = []
        for item in candidates.prefix(3) {
            let cid = (item["id"] as? String) ?? ""
            let key = (item["accesskey"] as? String) ?? ""
            if cid.isEmpty || key.isEmpty { continue }
            let name = (item["song"] as? String) ?? ""
            let artist = (item["singer"] as? String) ?? ""
            let lurl = "https://lyrics.kugou.com/download?ver=1&client=pc&id=\(encodeQuery(cid))&accesskey=\(encodeQuery(key))&fmt=lrc&charset=utf8"
            guard let body = await fetchText(lurl, referer: "https://www.kugou.com/"),
                  let obj = unwrapJSON(body) as? [String: Any],
                  let content = obj["content"] as? String else { continue }
            let lyric = decodeMaybeBase64(content)
            if let r = makeResult(source: "酷狗", title: name, artist: artist, lyric: lyric) {
                out.append(r)
            }
        }
        return out
    }

    // MARK: - Public

    /// 手动“换歌词”：多来源并发搜索，去重后按时长接近度排序。
    static func searchAll(query: String, title: String, artist: String, duration: Double) async -> [LyricSearchResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        async let netease = searchNetEase(query: q)
        async let lrclib = searchLRCLIB(title: t.isEmpty ? q : t, artist: a)
        async let qq = searchQQ(query: q)
        async let kugou = searchKugou(query: q)
        let all = await [netease, lrclib, qq, kugou].flatMap { $0 }

        var seen = Set<String>()
        var unique: [LyricSearchResult] = []
        for item in all {
            let key = item.lyric.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
            if seen.contains(key) { continue }
            seen.insert(key)
            unique.append(item)
        }
        if duration > 1 {
            unique.sort { a, b in
                let da = abs((a.duration ?? a.endTime) - duration)
                let db = abs((b.duration ?? b.endTime) - duration)
                return da < db
            }
        }
        return Array(unique.prefix(24))
    }

    /// 自动歌词：歌手+歌名 → 仅歌名 → 去掉 Live/现场版等版本词再试；按时长挑最吻合的一版。
    static func fetchBest(title: String, artist: String, duration: Double) async -> LyricSearchResult? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasArtist = !cleanArtist.isEmpty && cleanArtist != "未知歌手"
        let query = hasArtist ? "\(cleanArtist) \(cleanTitle)" : cleanTitle

        var results = await searchAll(query: query, title: cleanTitle, artist: hasArtist ? cleanArtist : "", duration: duration)
        if results.isEmpty && hasArtist {
            results = await searchAll(query: cleanTitle, title: cleanTitle, artist: "", duration: duration)
        }
        if results.isEmpty {
            let base = SongName.versionBase(cleanTitle)
            if base != cleanTitle && !base.isEmpty {
                results = await searchAll(query: hasArtist ? "\(cleanArtist) \(base)" : base,
                                          title: base, artist: hasArtist ? cleanArtist : "", duration: duration)
            }
        }
        guard !results.isEmpty else { return nil }
        if duration > 1 {
            let best = results.min { a, b in
                abs(a.endTime - duration) < abs(b.endTime - duration)
            }
            return best ?? results.first
        }
        return results.first
    }
}
