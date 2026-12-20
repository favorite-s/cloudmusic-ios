import Foundation

struct LyricLine: Identifiable, Equatable, Hashable {
    let id: Int
    let time: Double
    let text: String
}

/// LRC 解析、当前行定位、扫光进度。对齐 Android PlayerActivity.parse / indexAt / 扫光逻辑。
enum LyricsLogic {

    static func parse(_ lrc: String) -> [LyricLine] {
        var raw: [(Double, String)] = []
        var offsetMs = 0.0
        let rows = lrc.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        for row in rows {
            let text = row.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            if text.hasPrefix("[offset:") && text.hasSuffix("]") {
                let start = text.index(text.startIndex, offsetBy: 8)
                let end = text.index(before: text.endIndex)
                let value = text[start..<end].trimmingCharacters(in: .whitespaces)
                if let ms = Double(value) { offsetMs = ms }
                continue
            }
            var times: [Double] = []
            var cursor = text.startIndex
            while let open = text[cursor...].firstIndex(of: "[") {
                guard let close = text[open...].firstIndex(of: "]") else { break }
                let tag = String(text[text.index(after: open)..<close])
                if let t = parseTimeTag(tag) {
                    times.append(t + offsetMs / 1000.0)
                }
                cursor = text.index(after: close)
                if cursor >= text.endIndex { break }
            }
            guard !times.isEmpty else { continue }
            let contentStart: String.Index
            if let lastClose = text.lastIndex(of: "]"), lastClose >= text.startIndex {
                contentStart = text.index(after: lastClose)
            } else {
                contentStart = text.startIndex
            }
            let content = String(text[contentStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if content.isEmpty { continue }
            for t in times { raw.append((max(0, t), content)) }
        }
        raw.sort { $0.0 < $1.0 }
        return raw.enumerated().map { idx, pair in
            LyricLine(id: idx, time: pair.0, text: pair.1)
        }
    }

    private static func parseTimeTag(_ tag: String) -> Double? {
        guard tag.contains(":") else { return nil }
        let parts = tag.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2, let min = Double(parts[0]) else { return nil }
        let secPart = String(parts[1])
        var sec: Double
        var frac = 0.0
        if let dot = secPart.firstIndex(of: ".") {
            guard let s = Double(secPart[..<dot]) else { return nil }
            sec = s
            let f = String(secPart[secPart.index(after: dot)...])
            if let value = Double(f) {
                frac = value / pow(10.0, Double(f.count))
            }
        } else {
            guard let s = Double(secPart.trimmingCharacters(in: .whitespaces)) else { return nil }
            sec = s
        }
        return min * 60.0 + sec + frac
    }

    /// 最后一句的时间（秒）。
    static func lastTime(_ lines: [LyricLine]) -> Double {
        lines.last?.time ?? 0
    }

    static func lastTime(lrc: String) -> Double {
        lastTime(parse(lrc))
    }

    static func usable(_ lrc: String) -> Bool {
        guard lrc.contains("["), lrc.contains(":") else { return false }
        return parse(lrc).count >= 2
    }

    /// 当前行索引；在当前时间还没到第一句时返回 -1。
    static func index(at time: Double, lines: [LyricLine]) -> Int {
        guard !lines.isEmpty else { return -1 }
        var lo = 0
        var hi = lines.count - 1
        var ans = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= time {
                ans = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return ans
    }

    /// 当前行扫光进度 0...1。传入的是应用了用户偏移后的播放时间（秒）。
    static func sweepProgress(at time: Double, index: Int, lines: [LyricLine], duration: Double) -> Double {
        guard index >= 0, index < lines.count else { return 0 }
        let start = lines[index].time
        let next: Double
        if index + 1 < lines.count {
            next = lines[index + 1].time
        } else {
            // 对齐 Android PlayerActivity.paintKaraoke：最后一句固定按 4 秒扫完
            // （旧实现用整首歌时长当 span，尾奏长时最后一句会扫得比 Android 慢很多）。
            next = start + 4.0
        }
        let span = next - start
        if span <= 0.05 { return 1.0 }
        return min(1.0, max(0.0, (time - start) / span))
    }

    /// 把歌词文本截成用于搜索卡片的预览。
    static func preview(_ lrc: String, lineLimit: Int = 3) -> String {
        let lines = parse(lrc)
        if lines.isEmpty {
            return lrc.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120).description
        }
        return lines.prefix(lineLimit).map { $0.text }.joined(separator: " / ")
    }

    /// 按播放时间取“当前行 + 下一句”，用于底部播放条和封面页两行歌词。
    static func currentAndNext(lines: [LyricLine], at time: Double) -> (current: LyricLine?, next: LyricLine?) {
        let idx = index(at: time, lines: lines)
        if idx < 0 {
            return (nil, lines.first)
        }
        let next = idx + 1 < lines.count ? lines[idx + 1] : nil
        return (lines[idx], next)
    }
}
