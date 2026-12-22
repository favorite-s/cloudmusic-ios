import Foundation

/// 文件名规整、歌手/歌名拆分、非音乐过滤、同名合并规则。
/// 规则移植自 Android 9.17.0 的 SongName / NonMusic / Organize / MainActivity.buildGroupPlan。
enum SongName {

    static let sameSizeTolerance: Int64 = 512 * 1024

    /// 2.3.10：正则缓存。rebuildDisplay（1156 首 buildPlan/titleKey）里 versionBase 每首都会跑
    /// 括号/版本后缀正则；以前 `NSRegularExpression(pattern:)` 每次调用重新编译 → 真机重建一次 **1.3s**
    /// （2.3.9 日志 `[perf] rebuildDisplay ... took=1307ms` ×3）。缓存后同一 pattern 只编译一次。
    private static let regexLock = NSLock()
    private static var regexCache: [String: NSRegularExpression] = [:]

    private static func cachedRegex(_ pattern: String,
                                    options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        let key = "\(options.rawValue)|\(pattern)"
        regexLock.lock()
        defer { regexLock.unlock() }
        if let hit = regexCache[key] { return hit }
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        if regexCache.count < 256 { regexCache[key] = re }
        return re
    }

    private static func replacing(_ pattern: String, in text: String, with template: String,
                                 options: NSRegularExpression.Options = []) -> String {
        guard let re = cachedRegex(pattern, options: options) else { return text }
        let full = NSRange(text.startIndex..., in: text)
        return re.stringByReplacingMatches(in: text, options: [], range: full, withTemplate: template)
    }

    /// 去掉 [mqms2]、结尾 (1) 这类下载器后缀，保留扩展名；顺手压掉多余空格。
    static func clean(_ raw: String) -> String {
        var name = raw
        name = replacing("(?i)\\s*\\[mqms\\d*\\]\\s*", in: name, with: " ")
        name = replacing("\\s*\\(\\d+\\)\\s*(\\.[A-Za-z0-9]{2,5})?$", in: name, with: "$1")
        name = replacing("\\s+", in: name, with: " ")
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        name = replacing("\\s+(\\.[A-Za-z0-9]{2,5})$", in: name, with: "$1")
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func base(_ raw: String) -> String {
        let name = clean(raw)
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return name }
        return String(name[..<dot])
    }

    /// 按分隔符切出左右两段，不做顺序判断。
    static func parts(_ raw: String) -> (String, String) {
        let name = base(raw)
        if let r = name.range(of: " - ") {
            return (String(name[..<r.lowerBound]).trimmingCharacters(in: .whitespaces),
                    String(name[r.upperBound...]).trimmingCharacters(in: .whitespaces))
        }
        if let r = name.range(of: "-") {
            let left = String(name[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            let right = String(name[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !left.isEmpty { return (left, right) }
        }
        return ("", name.trimmingCharacters(in: .whitespaces))
    }

    /// 返回 {歌手, 歌名}；顺序明显放反（左侧带 01/02 这类序号）时自动换回来。
    static func split(_ raw: String) -> (artist: String, title: String) {
        let pair = parts(raw)
        if pair.0.isEmpty { return ("", pair.1) }
        if trackNo(pair.0) > 0 && trackNo(pair.1) == 0 {
            return (pair.1, stripTrackNo(pair.0))
        }
        return (pair.0, pair.1)
    }

    /// 不清理后缀、不做顺序纠正的原始拆分。
    static func splitRaw(_ raw: String) -> (artist: String, title: String) {
        var name = raw
        if let dot = name.lastIndex(of: "."), dot != name.startIndex {
            name = String(name[..<dot])
        }
        if let r = name.range(of: " - ") {
            return (String(name[..<r.lowerBound]).trimmingCharacters(in: .whitespaces),
                    String(name[r.upperBound...]).trimmingCharacters(in: .whitespaces))
        }
        if let r = name.range(of: "-") {
            let left = String(name[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            let right = String(name[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !left.isEmpty { return (left, right) }
        }
        return ("", name.trimmingCharacters(in: .whitespaces))
    }

    /// organize=false 时完全不整理；否则优先使用联网纠正后的 artist/title。
    static func of(_ song: Song, organize: Bool) -> (artist: String, title: String) {
        if !organize { return splitRaw(song.name) }
        if let artist = song.artist, let title = song.title,
           !artist.isEmpty || !title.isEmpty {
            if !title.isEmpty {
                let cleaned = stripNumericIdSuffix(stripUploadTimestamp(title))
                return (artist.isEmpty ? "未知歌手" : artist, cleaned)
            }
        }
        return split(song.name)
    }

    static func displayTitle(_ song: Song, organize: Bool) -> String {
        let pair = of(song, organize: organize)
        if pair.title.isEmpty { return song.name }
        return organize ? stripNumericIdSuffix(stripUploadTimestamp(pair.title)) : pair.title
    }

    static func displayArtist(_ song: Song, organize: Bool) -> String {
        let pair = of(song, organize: organize)
        return pair.artist.isEmpty ? "未知歌手" : pair.artist
    }

    private static let bracketSuffix =
        "\\s*[（(\\[【][^（()）\\[\\]【】]*[）)\\]】]\\s*$"
    private static let versionSuffix =
        "(?i)(?:\\s+|\\s*[-－—]\\s*)(live|现场版?|演唱会版?|伴奏|纯音乐|dj版?|remix|混音|铃声版?|完整版|正式版|电视版|电影版|acoustic|instrumental|karaoke|翻唱|女声版|男声版|粤语版|国语版)\\s*$"
    /// 云盘同名上传自动加的时间戳：`_20190730_220150` / `_20190814_011654` / 仅日期 `_20190730`。
    /// 与 Android 对齐后的口径：必须有下划线/空白前缀 + 合法日期，时间可选；不碰普通数字年份。
    private static let uploadTimestampSuffix =
        "(?i)[_\\s]+((?:19|20)\\d{2})(0[1-9]|1[0-2])(0[1-9]|[12]\\d|3[01])(?:[_\\s]?([01]\\d|2[0-3])([0-5]\\d)([0-5]\\d))?$"

    /// 去掉云盘给同名文件加的**上传时间戳**后缀（只认「日期+时分秒」且数值合法、前面有分隔符；
    /// 不会动「1984」「2002年的第一场雪」「7 Years」这类正常歌名）。
    /// Android 旧版 SongName.versionBase 没有处理这个，导致同名文件带 `_20190730_220150` 时各占一行；
    /// iOS 2.3.6 起合并同名时把这类时间戳视为同一首（显示标题也去掉后缀）。
    static func stripUploadTimestamp(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // 快速路径：没有 "数字结尾" 的标题（99% 的歌）直接返回，避免搜索过滤时对 1000+ 首逐个跑正则。
        guard let last = trimmed.last, last.isNumber else { return trimmed }
        guard let re = cachedRegex(uploadTimestampSuffix) else { return trimmed }
        let ns = trimmed as NSString
        guard let m = re.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else { return trimmed }
        func val(_ index: Int) -> Int {
            guard index < m.numberOfRanges, m.range(at: index).location != NSNotFound else { return -1 }
            return Int(ns.substring(with: m.range(at: index))) ?? -1
        }
        let year = val(1), month = val(2), day = val(3)
        let hasTime = m.range(at: 4).location != NSNotFound
        let hour = hasTime ? val(4) : 0, minute = hasTime ? val(5) : 0, second = hasTime ? val(6) : 0
        guard (1970...2099).contains(year), (1...12).contains(month), (1...31).contains(day),
              (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second) else { return trimmed }
        let result = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? trimmed : result
    }

    /// 纯数字歌名后跟 `_2` / `_3` 这种重复下载后缀：`dd-211988085_2.mp3` 的标题 `211988085_2`
    /// → `211988085`。只在**前半段全是数字**时剥，避免动 `9277`（无后缀）、`9277☆…_3`、`Track_2`。
    private static let numericIdSuffix = "^(\\d+)_(\\d{1,3})$"

    static func stripNumericIdSuffix(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last, last.isNumber,
              let re = cachedRegex(numericIdSuffix) else { return trimmed }
        let ns = trimmed as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let m = re.firstMatch(in: trimmed, range: range), m.range(at: 1).location != NSNotFound else { return trimmed }
        let base = ns.substring(with: m.range(at: 1))
        return base.isEmpty ? trimmed : base
    }

    /// 合并同名歌曲时用的“基础歌名”：去掉末尾括号版本说明与 Live/DJ 等版本词。
    static func versionBase(_ title: String) -> String {
        var s = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let original = s
        var guardCount = 0
        while !s.isEmpty && guardCount < 8 {
            let prev = s
            s = stripUploadTimestamp(s).trimmingCharacters(in: .whitespacesAndNewlines)
            s = stripNumericIdSuffix(s).trimmingCharacters(in: .whitespacesAndNewlines)
            s = replacing(bracketSuffix, in: s, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            s = replacing(versionSuffix, in: s, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            guardCount += 1
            if s == prev { break }
        }
        return s.isEmpty ? original : s
    }

    /// 去重 key：去掉后缀和扩展名、忽略大小写和空格。
    static func key(_ raw: String) -> String {
        replacing("\\s+", in: base(raw), with: "").trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// 归一化字符串（忽略空格和常见标点）。
    static func norm(_ value: String) -> String {
        replacing("[\\s.。，,·、'\"·]", in: value, with: "").lowercased()
    }

    /// 前导曲目序号（01/02/3. 之类），没有返回 0。
    static func trackNo(_ value: String) -> Int {
        guard let re = cachedRegex("^(\\d{1,2})(?=\\D)") else { return 0 }
        let full = NSRange(value.startIndex..., in: value)
        guard let m = re.firstMatch(in: value, range: full),
              let digitRange = Range(m.range(at: 1), in: value),
              let wholeRange = Range(m.range, in: value) else { return 0 }
        let digits = String(value[digitRange])
        let rest = value[wholeRange.upperBound...]
        let leadingZero = digits.count == 2 && digits.first == "0"
        var separated = false
        if let first = rest.first {
            separated = " .、-_)]".contains(first) || first == " "
        }
        if leadingZero || separated { return Int(digits) ?? 0 }
        return 0
    }

    private static func stripTrackNo(_ value: String) -> String {
        replacing("^\\d{1,2}\\s*[.、\\-_)\\] ]?\\s*", in: value, with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private static let nonMusicKeywords: [String] = [
        "教你", "炒股", "股票", "课程", "教程", "网课", "公开课", "讲座", "培训",
        "有声书", "有声小说", "评书", "相声", "朗读", "播讲", "讲书", "听书",
        "直播回放", "录音", "白噪音", "助眠", "催眠", "睡前故事", "单词", "英语听力"
    ]

    /// 课程/有声书/评书这类不是音乐的文件，整理开启时从列表里屏蔽（数据不删）。
    static func isNonMusic(_ name: String) -> Bool {
        let text = clean(name).lowercased()
        for keyword in nonMusicKeywords {
            if text.contains(keyword) { return true }
        }
        if let re = cachedRegex(".*第[0-9一二三四五六七八九十百千]+[集课讲回章节].*"),
           re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
            return true
        }
        return false
    }

    /// 封面搜索词：去扩展名、去 [..] / (数字) / 【..】 噪声。
    static func searchQuery(_ name: String) -> String {
        var raw = name
        if let dot = raw.lastIndex(of: "."), dot != raw.startIndex { raw = String(raw[..<dot]) }
        raw = replacing("\\[[^\\]]*\\]", in: raw, with: " ")
        raw = replacing("\\(\\d+\\)", in: raw, with: " ")
        raw = replacing("【[^】]*】", in: raw, with: " ")
        raw = replacing("\\s+", in: raw, with: " ").trimmingCharacters(in: .whitespaces)
        return raw
    }
}

// MARK: - Grouping plan

struct LibraryPlan {
    var local: [Song] = []
    var favorites: [Song] = []
    /// 原始 song.id → 当前显示代表行的 id
    var localRepByRawId: [String: String] = [:]
    var favoriteRepByRawId: [String: String] = [:]
    var titleKeyByRawId: [String: String] = [:]
}

enum LibraryOrganizer {

    static func sortSongs(_ songs: [Song], mode: Int, organize: Bool) -> [Song] {
        let indexed = Array(songs.enumerated())
        switch mode {
        case 1:
            return indexed.sorted { a, b in
                let ta = SongName.displayTitle(a.element, organize: organize)
                let tb = SongName.displayTitle(b.element, organize: organize)
                let c = ta.localizedStandardCompare(tb)
                if c == .orderedSame { return a.offset < b.offset }
                return c == .orderedAscending
            }.map { $0.element }
        case 2:
            return indexed.sorted { a, b in
                let aa = SongName.displayArtist(a.element, organize: organize)
                let ab = SongName.displayArtist(b.element, organize: organize)
                let c = aa.localizedStandardCompare(ab)
                if c == .orderedSame { return a.offset < b.offset }
                return c == .orderedAscending
            }.map { $0.element }
        case 3:
            return indexed.sorted { a, b in
                if a.element.size != b.element.size { return a.element.size < b.element.size }
                return a.offset < b.offset
            }.map { $0.element }
        default:
            return songs
        }
    }

    /// 「我喜欢的」排序（三端统一最终版 · id-first）：
    /// 1) 组内最大 addedAt（>0）的在前，按时间新 → 旧；老数据 addedAt = 0 全部垫后；
    /// 2) 相同时间（含都为 0）不再用曲库顺序，而是稳定的跨设备键（全部 UTF-16 code unit 降序）：
    ///    代表行 song id 字符串 → 代表行原始文件名 name → size → titleKey（最后兜底）。
    ///    字符串比较按 UTF-16 code unit（与 Java String.compareTo / JS 字符串比较一致，不用 locale）。
    /// 收藏页固定用这个顺序，与「本地音乐」的 sortMode 无关。
    static func orderFavorites(_ favorites: [Song],
                               addedAtByRepId: [String: Int64],
                               titleKeyByRepId: [String: String] = [:]) -> [Song] {
        let indexed = Array(favorites.enumerated())
        return indexed.sorted { a, b in
            let sa = a.element
            let sb = b.element
            let ta = max(0, addedAtByRepId[sa.id] ?? 0)
            let tb = max(0, addedAtByRepId[sb.id] ?? 0)
            let aHas = ta > 0
            let bHas = tb > 0
            if aHas != bHas { return aHas }
            if aHas, ta != tb { return ta > tb }
            // 同 ts：id 字符串（不转数字）→ 原文件名 → 大小 → 基础歌名键（最后兜底）。
            let cId = utf16Descending(sa.id, sb.id)
            if cId != 0 { return cId > 0 }
            let cName = utf16Descending(sa.name, sb.name)
            if cName != 0 { return cName > 0 }
            if sa.size != sb.size { return sa.size > sb.size }
            let titleA = titleKeyByRepId[sa.id] ?? titleKey(sa, organize: true)
            let titleB = titleKeyByRepId[sb.id] ?? titleKey(sb, organize: true)
            return utf16Descending(titleA, titleB) > 0
        }.map { $0.element }
    }

    /// 「我喜欢的」显示顺序（供 AppModel.rebuildDisplay 与单测共用）：
    /// 先按 strict-id 匹配得到每组的 addedAt（组内 max）与 titleKey，再交给 `orderFavorites`。
    /// 代表行 = 组内已收藏版本中 size 最大、同 size 取 id 字符串较小者（由 buildPlan 选出）。
    static func favoriteDisplaySongs(plan: LibraryPlan, activeSongs: [Song],
                                     favoriteIds: Set<String>, favorites: [FavoriteItem]) -> [Song] {
        var addedAtByRep: [String: Int64] = [:]
        for song in activeSongs where favoriteIds.contains(song.id) {
            let matched = favorites.filter { SyncLogic.favoriteMatched($0, song: song) }
            guard let newest = matched.map({ $0.addedAt }).max() else { continue }
            let rep = plan.favoriteRepByRawId[song.id] ?? song.id
            addedAtByRep[rep] = max(addedAtByRep[rep] ?? 0, newest)
        }
        var titleKeyByRep: [String: String] = [:]
        for rep in plan.favorites {
            titleKeyByRep[rep.id] = plan.titleKeyByRawId[rep.id] ?? titleKey(rep, organize: true)
        }
        return orderFavorites(plan.favorites, addedAtByRepId: addedAtByRep,
                              titleKeyByRepId: titleKeyByRep)
    }

    /// 按 UTF-16 code unit 比较的字典序；返回 >0 表示 lhs 排在后面（降序时 lhs 优先）。
    private static func utf16Descending(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs.utf16)
        let b = Array(rhs.utf16)
        let n = min(a.count, b.count)
        if n > 0 {
            for i in 0..<n where a[i] != b[i] {
                return a[i] > b[i] ? 1 : -1
            }
        }
        if a.count == b.count { return 0 }
        return a.count > b.count ? 1 : -1
    }

    static func titleKey(_ song: Song, organize: Bool) -> String {
        let pair = SongName.of(song, organize: true)
        let title = pair.title.isEmpty ? SongName.base(song.name) : pair.title
        let normalized = SongName.norm(SongName.versionBase(title))
        return normalized.isEmpty ? SongName.key(song.name) : normalized
    }

    /// 完整显示计划：与 Android `buildGroupPlan` + `fillLocalOrder` 对齐。
    static func buildPlan(songs: [Song], favoriteIds: Set<String>,
                          organize: Bool, mergeSameName: Bool, sortMode: Int) -> LibraryPlan {
        var plan = LibraryPlan()
        let ordered = sortSongs(songs, mode: sortMode, organize: organize)
        for s in ordered { plan.titleKeyByRawId[s.id] = titleKey(s, organize: organize) }

        if !organize && !mergeSameName {
            plan.local = ordered
            plan.favorites = ordered.filter { favoriteIds.contains($0.id) }
            for s in ordered {
                plan.localRepByRawId[s.id] = s.id
                plan.favoriteRepByRawId[s.id] = s.id
            }
            return plan
        }

        var groups: [String: [Song]] = [:]
        var tokenOrder: [String] = []
        var tokenByRawId: [String: String] = [:]

        if mergeSameName {
            for s in ordered {
                if organize && SongName.isNonMusic(s.name) { continue }
                let tk = plan.titleKeyByRawId[s.id] ?? s.id
                let token = "T:\(tk)"
                if groups[token] == nil {
                    groups[token] = []
                    tokenOrder.append(token)
                }
                groups[token]!.append(s)
                tokenByRawId[s.id] = token
            }
        } else {
            // organize == true, mergeSameName == false: 同名且体积差 < 0.5MB 的版本并为一组。
            var byTitle: [String: [Song]] = [:]
            var titleOrder: [String] = []
            for s in ordered {
                if SongName.isNonMusic(s.name) { continue }
                let tk = plan.titleKeyByRawId[s.id] ?? s.id
                if byTitle[tk] == nil {
                    byTitle[tk] = []
                    titleOrder.append(tk)
                }
                byTitle[tk]!.append(s)
            }
            for tk in titleOrder {
                let members = (byTitle[tk] ?? []).sorted { a, b in
                    a.size != b.size ? a.size > b.size : a.id < b.id
                }
                var cluster = -1
                var clusterMax: Int64 = -1
                for s in members {
                    if cluster < 0 || clusterMax - s.size >= SongName.sameSizeTolerance {
                        cluster += 1
                        clusterMax = s.size
                    }
                    let token = "S:\(tk)#\(cluster)"
                    if groups[token] == nil {
                        groups[token] = []
                        tokenOrder.append(token)
                    }
                    groups[token]!.append(s)
                    tokenByRawId[s.id] = token
                }
            }
        }

        var localReps: [String: Song] = [:]
        var favReps: [String: Song] = [:]

        for token in tokenOrder {
            let members = groups[token] ?? []
            guard !members.isEmpty else { continue }
            let favMembers = members.filter { favoriteIds.contains($0.id) }
            let bestFav = favMembers.max { a, b in
                a.size != b.size ? a.size < b.size : a.id > b.id
            }
            let largest = members.max { a, b in
                a.size != b.size ? a.size < b.size : a.id > b.id
            }!
            let localRep = bestFav ?? largest
            localReps[token] = localRep
            if let bestFav { favReps[token] = bestFav }
            for m in members { plan.localRepByRawId[m.id] = localRep.id }
            if let bestFav {
                for m in members { plan.favoriteRepByRawId[m.id] = bestFav.id }
            }
        }

        // 本地列表顺序：同名组相邻（跟随首次出现顺序），组内体积大的在前。
        let localRepIds = Set(localReps.values.map { $0.id })
        var groupOrder: [String] = []
        var localByTitle: [String: [Song]] = [:]
        for s in ordered where localRepIds.contains(s.id) {
            let tk = plan.titleKeyByRawId[s.id] ?? s.id
            if localByTitle[tk] == nil {
                localByTitle[tk] = []
                groupOrder.append(tk)
            }
            localByTitle[tk]!.append(s)
        }
        for tk in groupOrder {
            let members = (localByTitle[tk] ?? []).sorted { a, b in
                a.size != b.size ? a.size > b.size : a.id < b.id
            }
            plan.local.append(contentsOf: members)
        }

        // 我喜欢的：沿用全库排序顺序，每个合并组只出现一首（有声明的收藏版本）。
        var emitted = Set<String>()
        for s in ordered {
            guard let token = tokenByRawId[s.id],
                  let fav = favReps[token],
                  fav.id == s.id,
                  !emitted.contains(token) else { continue }
            emitted.insert(token)
            plan.favorites.append(s)
        }
        return plan
    }
}
