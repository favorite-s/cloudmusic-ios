import Foundation

/// 歌词搜索 / 自动匹配探针（仅 workflow_dispatch 测试用）：
/// 用真实四来源跑搜索与自动匹配，输出排序与各维度分数，验证 2.3.5 的综合打分。
@main
struct LyricProbe {
    static func main() async {
        setvbuf(stdout, nil, _IONBF, 0)
        let cases: [(String, String, Double)] = [
            ("晴天", "周杰伦", 269),
            ("青花瓷", "周杰伦", 239),
            ("起风了", "买辣椒也用券", 325),
            ("摄影艺术", "许嵩", 241),
            ("七里香", "周杰伦", 299)
        ]
        var rows: [[String: Any]] = []
        for (title, artist, dur) in cases {
            let t0 = Date()
            let all = await LyricProviders.searchAll(query: "\(artist) \(title)", title: title, artist: artist, duration: dur)
            let searchMs = Int(Date().timeIntervalSince(t0) * 1000)
            let top: [[String: Any]] = all.prefix(6).map {
                ["source": $0.source, "title": $0.title, "artist": $0.artist,
                 "duration": $0.duration ?? -1, "endTime": $0.endTime]
            }
            let t1 = Date()
            let best = await LyricProviders.fetchBest(title: title, artist: artist, duration: dur)
            let autoMs = Int(Date().timeIntervalSince(t1) * 1000)
            var row: [String: Any] = ["query": "\(artist) \(title)", "targetDuration": dur,
                                      "searchMs": searchMs, "searchCount": all.count,
                                      "top": top, "autoMs": autoMs]
            if let best {
                row["auto"] = [
                    "source": best.result.source, "title": best.result.title, "artist": best.result.artist,
                    "duration": best.result.duration ?? -1, "endTime": best.result.endTime,
                    "total": best.score.total, "titleScore": best.score.title,
                    "artistScore": best.score.artist, "versionScore": best.score.version,
                    "durationScore": best.score.duration
                ]
            }
            rows.append(row)
            let autoText = best.map { "\($0.result.source) | \($0.result.title) - \($0.result.artist) | total=\(String(format: "%.2f", $0.score.total))" } ?? "nil"
            print("\(title) - \(artist): search \(all.count) in \(searchMs)ms | auto: \(autoText) (\(autoMs)ms)")
        }
        if let data = try? JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
           let text = String(data: data, encoding: .utf8) {
            print("PROBE_JSON_BEGIN")
            print(text)
            print("PROBE_JSON_END")
            if let out = CommandLine.arguments.dropFirst().first {
                try? text.write(toFile: out, atomically: true, encoding: .utf8)
            }
        }
    }
}
