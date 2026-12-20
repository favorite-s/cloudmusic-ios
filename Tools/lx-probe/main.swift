import Foundation
import Darwin

// macOS 命令行探针：用同一份 OnlineLxRuntime.swift 实测 17 个 LX 用户源（连接 / 搜索 / 取链）。
// 不参与 App 构建；只用于 GitHub Actions LX 探针。

func isoNow() -> String {
    let f = ISO8601DateFormatter()
    return f.string(from: Date())
}

func writeReport(_ report: [String: Any], to path: String?) {
    guard let path, let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) else { return }
    try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
}

func runProbe() async {
    setvbuf(stdout, nil, _IONBF, 0)
    let args = CommandLine.arguments
    let seedPath = args.count > 1 ? args[1] : "Sources/Resources/lx-sources-seed.json"
    let outPath = args.count > 2 ? args[2] : "/tmp/lx-probe-report.json"
    let startedAt = isoNow()
    var report: [String: Any] = ["startedAt": startedAt, "ok": false]
    guard let seedData = try? Data(contentsOf: URL(fileURLWithPath: seedPath)),
          let seedSources = try? JSONDecoder().decode([OnlineSource].self, from: seedData) else {
        report["fatal"] = "无法读取 seed: \(seedPath)"
        writeReport(report, to: outPath)
        print("FATAL seed")
        exit(2)
    }
    print("seed sources: \(seedSources.count)")
    print("runtime init ...")
    let runtime = OnlineLxRuntime.shared
    print("runtime ready")

    // 1) 连接测试：17 源全部 load/init，并发 ≤3（与 Runtime.loadEnabled 相同策略）。
    var loadResults: [OnlineSourceTestResult] = []
    var start = 0
    while start < seedSources.count {
        let end = min(start + 3, seedSources.count)
        print("load chunk \(start)..<\(end)")
        await withTaskGroup(of: (Int, OnlineSourceTestResult).self) { group in
            for i in start..<end {
                let s = seedSources[i]
                group.addTask { (i, await runtime.testSource(s)) }
            }
            var chunk: [(Int, OnlineSourceTestResult)] = []
            for await r in group { chunk.append(r) }
            chunk.sort { $0.0 < $1.0 }
            loadResults.append(contentsOf: chunk.map { $0.1 })
        }
        start = end
    }
    let loadArr: [[String: Any]] = loadResults.map {
        ["id": $0.id, "name": $0.name, "ok": $0.ok, "message": $0.message, "ms": $0.ms]
    }
    report["load"] = loadArr
    report["loadOk"] = loadResults.filter { $0.ok }.count
    report["loadTotal"] = loadResults.count
    print("LOAD ok \(loadResults.filter { $0.ok }.count)/\(loadResults.count)")
    for r in loadResults where !r.ok { print("  FAIL \(r.name): \(r.message)") }

    // 2) 搜索「晴天」：聚合已启用 LX 搜索源。
    let searchStart = Date()
    let outcome = await runtime.search(keyword: "晴天", sources: seedSources, quality: 0)
    let searchMs = Int(Date().timeIntervalSince(searchStart) * 1000)
    let sample = outcome.tracks.prefix(12).map { t -> [String: Any] in
        ["platform": t.platform, "name": t.name, "artist": t.artist, "id": t.key,
         "sourceLabel": t.sourceLabel, "quality": t.qualitySummary]
    }
    report["search"] = ["ms": searchMs, "tracks": outcome.tracks.count, "errors": outcome.errors, "sample": Array(sample)] as [String: Any]
    print("SEARCH tracks=\(outcome.tracks.count) ms=\(searchMs) errors=\(outcome.errors.count)")
    for e in outcome.errors { print("  searchErr: \(e)") }
    for t in outcome.tracks.prefix(8) { print("  \(t.platformName) | \(t.name) — \(t.artist) | \(t.sourceLabel) | \(t.qualitySummary)") }

    // 3) 取链：优先取搜索结果前几条（覆盖不同平台）；试听成功 = URL 200/206 + content-type 格式。
    var resolveArr: [[String: Any]] = []
    var picks: [OnlineSearchTrack] = []
    for t in outcome.tracks {
        if picks.count >= 6 { break }
        if picks.contains(where: { $0.platform == t.platform }) { continue }
        picks.append(t)
    }
    if picks.isEmpty {
        for t in outcome.tracks.prefix(3) { picks.append(t) }
    }
    for t in picks {
        let s0 = Date()
        do {
            let r = try await runtime.resolve(track: t, sources: seedSources, quality: 0)
            let ms = Int(Date().timeIntervalSince(s0) * 1000)
            let host = r.url.host ?? ""
            resolveArr.append(["platform": t.platform, "name": t.name, "ok": true, "quality": r.qualityLabel,
                               "format": r.format, "host": host, "ms": ms])
            print("RESOLVE ok \(t.platform) \(t.name): \(r.qualityLabel) \(r.format) \(host) \(ms)ms")
        } catch {
            let ms = Int(Date().timeIntervalSince(s0) * 1000)
            resolveArr.append(["platform": t.platform, "name": t.name, "ok": false, "error": error.localizedDescription, "ms": ms])
            print("RESOLVE fail \(t.platform) \(t.name): \(error.localizedDescription) \(ms)ms")
        }
    }
    report["resolve"] = resolveArr
    report["finishedAt"] = isoNow()
    report["ok"] = (report["loadOk"] as? Int ?? 0) == seedSources.count
    writeReport(report, to: outPath)
    print("REPORT written: \(outPath)")
}

@main
struct LxProbeMain {
    static func main() async {
        await runProbe()
        exit(0)
    }
}
