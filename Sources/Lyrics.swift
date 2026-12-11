import Foundation

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let time: Double
    let text: String
}

enum Lyrics {
    // MARK: - 入口

    static func embedded(in data: Data) -> String? {
        if let text = id3USLT(data) { return text }
        if let text = flacLyrics(data) { return text }
        return nil
    }

    static func parseLRC(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let pattern = "\\[(\\d{1,2}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        for raw in text.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let content = ns.substring(from: last.range.location + last.range.length)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { continue }
            for match in matches {
                let minute = Double(ns.substring(with: match.range(at: 1))) ?? 0
                let second = Double(ns.substring(with: match.range(at: 2))) ?? 0
                var fraction = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let raw = ns.substring(with: match.range(at: 3))
                    fraction = (Double(raw) ?? 0) / pow(10, Double(raw.count))
                }
                lines.append(LyricLine(id: lines.count, time: minute * 60 + second + fraction, text: content))
            }
        }
        return lines.sorted { $0.time < $1.time }.enumerated().map { index, line in
            LyricLine(id: index, time: line.time, text: line.text)
        }
    }

    // MARK: - 联网查询（网易云：封面 + 歌词）

    static func lookup(title: String, artist: String) async -> (lyric: String?, coverURL: String?) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return (nil, nil) }
        let query: String
        if artist.isEmpty || artist == "未知歌手" {
            query = cleanTitle
        } else {
            query = "\(cleanTitle) \(artist)"
        }
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return (nil, nil)
        }
        var songID: Int?
        var coverURL: String?
        if let search = await fetchJSON("https://music.163.com/api/search/get?s=\(encoded)&type=1&limit=3&offset=0") {
            if let result = search["result"] as? [String: Any],
               let songs = result["songs"] as? [[String: Any]],
               let first = songs.first {
                if let value = first["id"] as? Int {
                    songID = value
                } else if let value = first["id"] as? NSNumber {
                    songID = value.intValue
                }
                if let album = first["album"] as? [String: Any], let pic = album["picUrl"] as? String {
                    coverURL = pic
                }
            }
        }
        var lyric: String?
        if let id = songID {
            if let detail = await fetchJSON("https://music.163.com/api/song/lyric?id=\(id)&lv=-1&kv=-1&tv=-1"),
               let lrc = detail["lrc"] as? [String: Any],
               let text = lrc["lyric"] as? String,
               !text.isEmpty {
                lyric = text
            }
        }
        return (lyric, coverURL)
    }

    private static func fetchJSON(_ urlString: String) async -> [String: Any]? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 4
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        request.setValue(Cloud189API.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("appver=2.9.7", forHTTPHeaderField: "Cookie")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    // MARK: - ID3v2 (MP3)

    private static func id3USLT(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count > 10, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 else { return nil }
        let version = bytes[3]
        let tagSize = syncSafe(Array(bytes[6..<10]))
        let end = min(bytes.count, 10 + tagSize)
        var offset = 10
        while offset + 10 <= end {
            let frameID = String(decoding: bytes[offset..<offset + 4], as: UTF8.self)
            let rawSize = Int(bytes[offset + 4]) << 24 | Int(bytes[offset + 5]) << 16
                | Int(bytes[offset + 6]) << 8 | Int(bytes[offset + 7])
            let frameSize = version >= 4 ? syncSafe(Array(bytes[offset + 4..<offset + 8])) : rawSize
            let dataStart = offset + 10
            guard frameSize > 0, dataStart + frameSize <= end else { break }
            if frameID == "USLT" || frameID == "SYLT" {
                if let text = decodeFrame(Array(bytes[dataStart..<dataStart + frameSize])) {
                    return text
                }
            }
            offset = dataStart + frameSize
        }
        return nil
    }

    private static func decodeFrame(_ frame: [UInt8]) -> String? {
        guard let encoding = frame.first else { return nil }
        var body = Array(frame.dropFirst())
        if body.count >= 3 {
            body = Array(body.dropFirst(3))
        }
        let text: String?
        switch encoding {
        case 1, 2:
            text = String(bytes: body, encoding: .utf16)
        case 3:
            text = String(bytes: body, encoding: .utf8)
        default:
            text = String(bytes: body, encoding: .isoLatin1)
        }
        guard let value = text else { return nil }
        let cleaned = value.replacingOccurrences(of: "\u{0}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func syncSafe(_ bytes: [UInt8]) -> Int {
        var value = 0
        for byte in bytes.prefix(4) {
            value = value << 7 | Int(byte & 0x7F)
        }
        return value
    }

    // MARK: - FLAC

    private static func flacLyrics(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count > 8, String(decoding: bytes[0..<4], as: UTF8.self) == "fLaC" else { return nil }
        var offset = 4
        while offset + 4 <= bytes.count {
            let header = bytes[offset]
            let isLast = (header & 0x80) != 0
            let type = header & 0x7F
            let length = Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
            let start = offset + 4
            let end = start + length
            guard end <= bytes.count else { return nil }
            if type == 4 {
                return vorbisLyrics(Array(bytes[start..<end]))
            }
            if isLast { return nil }
            offset = end
        }
        return nil
    }

    private static func vorbisLyrics(_ block: [UInt8]) -> String? {
        var offset = 0
        func readUInt32() -> Int? {
            guard offset + 4 <= block.count else { return nil }
            let value = Int(block[offset]) | Int(block[offset + 1]) << 8
                | Int(block[offset + 2]) << 16 | Int(block[offset + 3]) << 24
            offset += 4
            return value
        }
        guard let vendorLength = readUInt32(), offset + vendorLength <= block.count else { return nil }
        offset += vendorLength
        guard let count = readUInt32() else { return nil }
        for _ in 0..<count {
            guard let length = readUInt32(), offset + length <= block.count else { break }
            let entry = String(decoding: block[offset..<offset + length], as: UTF8.self)
            offset += length
            let upper = entry.uppercased()
            if upper.hasPrefix("LYRICS=") || upper.hasPrefix("UNSYNCEDLYRICS=") {
                if let range = entry.firstIndex(of: "=") {
                    let value = String(entry[entry.index(after: range)...])
                    if !value.isEmpty { return value }
                }
            }
        }
        return nil
    }
}
