import Foundation

/// 歌词候选的综合匹配打分：歌名 / 歌手 / 版本 / 真实时长。
///
/// 2.3.5：iOS「换歌词」排序与自动匹配共用这一套（对齐 PC 的“歌词四源综合打分”思路）。
/// 旧实现自动匹配只比“歌词最后一句时间 vs 真实时长”，换歌词只按时长排；
/// 这样同名翻唱、Live/伴奏、错歌手但时长接近的版本都可能排到前面。
/// 纯逻辑，便于 LogicTests 覆盖；网络与解析在 LyricProviders。
enum LyricMatchLogic {

    struct Score: Equatable {
        let total: Double
        let title: Double
        let artist: Double
        let version: Double
        let duration: Double
    }

    private static let titleWeight = 0.42
    private static let artistWeight = 0.22
    private static let versionWeight = 0.12
    private static let durationWeight = 0.24

    // MARK: - 归一化

    private static func replacing(_ pattern: String, in text: String, with template: String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return text }
        let full = NSRange(text.startIndex..., in: text)
        return re.stringByReplacingMatches(in: text, options: [], range: full, withTemplate: template)
    }

    private static func compact(_ value: String) -> String {
        let lower = value.lowercased()
        let scalars = lower.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    /// 歌名比较前：去 Live/伴奏 等版本词与末尾括号版本、去 feat. 尾巴、去标点空格。
    static func normalizeTitle(_ value: String) -> String {
        var s = value
        s = replacing("(?i)\\b(feat\\.?|ft\\.?|featuring)\\b.*$", in: s, with: "")
        s = SongName.versionBase(s)
        return compact(s)
    }

    private static let artistSeparator = "(?i)[/、,，&;；]|\\b(?:feat\\.?|ft\\.?|featuring|with)\\b"

    static func artistTokens(_ value: String) -> [String] {
        var s = value
        if s.contains("未知歌手") { s = s.replacingOccurrences(of: "未知歌手", with: "") }
        s = replacing(artistSeparator, in: s, with: "|")
        return s.components(separatedBy: "|").map(compact).filter { !$0.isEmpty }
    }

    // MARK: - 各维度分数（0...1）

    private static func levenshtein(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        var current = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }

    static func titleScore(target: String, candidate: String) -> Double {
        let t = normalizeTitle(target)
        let c = normalizeTitle(candidate)
        guard !t.isEmpty, !c.isEmpty else { return 0 }
        if t == c { return 1.0 }
        if t.contains(c) || c.contains(t) {
            let ratio = Double(min(t.count, c.count)) / Double(max(t.count, c.count))
            return 0.70 + 0.27 * ratio
        }
        let maxLen = max(t.count, c.count)
        let dist = levenshtein(Array(t), Array(c))
        let similarity = 1.0 - Double(dist) / Double(maxLen)
        if similarity >= 0.86 {
            return 0.70 + 0.25 * (similarity - 0.86) / 0.14
        }
        if similarity >= 0.55 {
            return max(0, (similarity - 0.5) * 1.5)
        }
        return 0
    }

    static func artistScore(target: String, candidate: String) -> Double {
        let tt = artistTokens(target)
        guard !tt.isEmpty else { return 1.0 }           // 目标歌手未知：不因候选歌手扣分
        let cc = artistTokens(candidate)
        guard !cc.isEmpty else { return 0.30 }         // 候选缺歌手信息：轻微惩罚
        let tSet = Set(tt)
        let cSet = Set(cc)
        if tSet == cSet { return 1.0 }
        let inter = tSet.intersection(cSet).count
        if inter == 0 {
            let tj = tt.joined()
            let cj = cc.joined()
            if tj.contains(cj) || cj.contains(tj) { return 0.85 }
            return 0.12
        }
        let recall = Double(inter) / Double(tSet.count)
        let precision = Double(inter) / Double(cSet.count)
        // 目标歌手全部命中但候选多带了合作歌手，仍算较匹配；只命中一部分则明显降分。
        return 0.30 + 0.65 * (0.65 * recall + 0.35 * precision)
    }

    private static let versionPatterns: [(pattern: String, token: String)] = [
        ("(?i)\\blive\\b|现场版?|演唱会版?", "live"),
        ("(?i)instrumental|karaoke|伴奏版?|纯音乐|消音版?", "instrumental"),
        ("(?i)\\bremix\\b|混音版?", "remix"),
        ("(?i)\\bdj\\b|dj版", "dj"),
        ("(?i)\\bcover\\b|翻唱版?", "cover"),
        ("(?i)\\bacoustic\\b", "acoustic"),
        ("(?i)\\bringtone\\b|铃声版?", "ringtone"),
        ("(?i)女声版?", "female"),
        ("(?i)男声版?", "male"),
        ("粤语版?", "cantonese"),
        ("国语版?", "mandarin"),
        ("钢琴版?", "piano"),
        ("吉他版?", "guitar"),
        ("降调|降key|降key版?", "lowered"),
        ("升调|升key|升key版?", "raised"),
        ("加速版?|变速版?", "sped"),
        ("慢速版?|降速版?", "slowed"),
        ("完整版", "full"),
        ("剪辑版?|片段版?", "clip")
    ]

    static func versionTokens(_ title: String) -> Set<String> {
        let lower = title.lowercased()
        var out = Set<String>()
        for (pattern, token) in versionPatterns {
            if let re = try? NSRegularExpression(pattern: pattern, options: []),
               re.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)) != nil {
                out.insert(token)
            }
        }
        return out
    }

    static func versionScore(target: String, candidate: String) -> Double {
        let t = versionTokens(target)
        let c = versionTokens(candidate)
        if t == c { return 1.0 }
        if t.isEmpty { return 0.25 }     // 目标没写版本词，候选是 Live/伴奏/DJ 等 → 降权
        if c.isEmpty { return 0.35 }     // 目标明确是 Live/伴奏等，候选没写 → 降权
        let inter = t.intersection(c).count
        let union = t.union(c).count
        return 0.25 + 0.75 * Double(inter) / Double(max(1, union))
    }

    /// 候选真实时长优先；没有真实时长时退回“歌词最后一句时间”并给 4s 尾巴余量。
    static func durationScore(target: Double, candidateDuration: Double?, candidateEndTime: Double) -> Double {
        guard target > 1 else { return 1.0 }             // 目标时长未知：中性，不参与惩罚
        if let d = candidateDuration, d > 1 {
            let diff = abs(d - target)
            if diff <= 1.5 { return 1.0 }
            if diff >= 15 { return 0.0 }
            return 1.0 - (diff - 1.5) / 13.5
        }
        if candidateEndTime > 0 {
            let diff = max(0, abs(candidateEndTime - target) - 4.0)
            if diff <= 2.0 { return 0.95 }
            if diff >= 16.0 { return 0.05 }
            return 0.95 - (diff - 2.0) / 14.0 * 0.90
        }
        return 0.5
    }

    // MARK: - 综合

    static func score(targetTitle: String, targetArtist: String, targetDuration: Double,
                      candidateTitle: String, candidateArtist: String,
                      candidateDuration: Double?, candidateEndTime: Double) -> Score {
        let title = titleScore(target: targetTitle, candidate: candidateTitle)
        let artist = artistScore(target: targetArtist, candidate: candidateArtist)
        let version = versionScore(target: targetTitle, candidate: candidateTitle)
        let duration = durationScore(target: targetDuration, candidateDuration: candidateDuration,
                                     candidateEndTime: candidateEndTime)
        let total = titleWeight * title + artistWeight * artist
            + versionWeight * version + durationWeight * duration
        return Score(total: total, title: title, artist: artist, version: version, duration: duration)
    }

    /// 歌词正文去重 key：忽略时间标签、元数据标签、空白与大小写；同一份词不同时间轴只留评分最高的一条。
    static func lyricTextKey(_ lyric: String) -> String {
        var s = replacing("\\[[^\\]]*\\]", in: lyric, with: "")
        s = compact(s)
        if s.isEmpty { return compact(lyric) }
        return s
    }
}
