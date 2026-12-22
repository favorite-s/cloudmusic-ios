import Foundation
import SwiftUI
import UIKit

// MARK: - LX online sources (user-configured scripts)

extension AppModel {
    /// LX 在线试听歌曲：id 以 `lx:` 开头；播放头只在内存，不写云盘库 / 本地音乐 / 最近播放 / 同步。
    func isOnlineSong(_ song: Song) -> Bool {
        song.id.hasPrefix("lx:") || onlineStreamURLs[song.id] != nil
    }

    var onlineEnabledSummary: String {
        let total = onlineSources.sources.count
        let enabled = onlineSources.enabledCount
        if total == 0 { return "还没有 LX 用户源 · 到「管理在线音乐源」添加" }
        if !onlineSources.enabled { return "在线搜索已关闭 · 共 \(total) 个 LX 用户源" }
        return "已启用 \(enabled) / \(total) 个 LX 用户源 · 默认不内置"
    }

    @MainActor
    func setOnlineSources(_ update: (inout OnlineSourcesConfig) -> Void) {
        var cfg = onlineSources
        update(&cfg)
        let changed = cfg.sources != onlineSources.sources
        onlineSources = cfg
        OnlineSourcesStore.save(cfg)
        if changed {
            OnlineLxRuntime.shared.clearCache()
            onlineLastSearchQuery = ""
            onlineLastSearchOutcome = nil
            onlineLastSearchAt = 0
        }
    }

    @MainActor
    func setOnlineSearchEnabled(_ enabled: Bool) {
        var cfg = onlineSources
        cfg.enabled = enabled
        onlineSources = cfg
        OnlineSourcesStore.save(cfg)
        onlineLastSearchOutcome = nil
        onlineLastSearchAt = 0
    }

    @MainActor
    func setOnlineSourceEnabled(id: String, enabled: Bool) {
        setOnlineSources { cfg in
            if let i = cfg.sources.firstIndex(where: { $0.id == id }) { cfg.sources[i].enabled = enabled }
        }
    }

    @MainActor
    func deleteOnlineSource(id: String) {
        setOnlineSources { cfg in cfg.sources.removeAll { $0.id == id } }
    }

    @MainActor
    @discardableResult
    func upsertOnlineSource(_ source: OnlineSource) -> OnlineSource {
        var s = source
        s.type = "lx"
        s.name = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
        s.baseUrl = s.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        s.token = ""
        s.gdSource = ""
        if s.id.isEmpty {
            s.id = "lx-" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10).lowercased())
        }
        if s.name.isEmpty { s.name = "LX 音源" }
        setOnlineSources { cfg in
            if let i = cfg.sources.firstIndex(where: { $0.id == s.id }) { cfg.sources[i] = s }
            else { cfg.sources.append(s) }
        }
        return s
    }

    @MainActor
    func testOnlineSource(_ source: OnlineSource) async -> OnlineSourceTestResult {
        await OnlineLxRuntime.shared.testSource(source)
    }

    /// 全部用户源连接测试；加载脚本并发 ≤3（避免代理 / GitHub 连接被重置）。
    @MainActor
    func testAllOnlineSources() async -> [OnlineSourceTestResult] {
        let list = onlineSources.sources
        var results = [OnlineSourceTestResult?](repeating: nil, count: list.count)
        var start = 0
        while start < list.count {
            let end = min(start + 3, list.count)
            await withTaskGroup(of: (Int, OnlineSourceTestResult).self) { group in
                for i in start..<end {
                    let s = list[i]
                    group.addTask { (i, await OnlineLxRuntime.shared.testSource(s)) }
                }
                for await (i, r) in group { results[i] = r }
            }
            start = end
        }
        return results.compactMap { $0 }
    }

    @MainActor
    func searchOnline(_ keyword: String, onProgress: ((OnlineSearchProgress) -> Void)? = nil) async -> OnlineSearchOutcome {
        let cfg = onlineSources
        guard cfg.enabled else {
            return OnlineSearchOutcome(tracks: [], errors: ["在线搜索未开启：到 设置 → 在线音乐源 打开"])
        }
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        // 同关键词 300s 内复用上次聚合结果（试听返回 / 再开搜索都不重新慢搜；与 OnlineSearchView.onAppear 的 300s 一致）。
        if kw == onlineLastSearchQuery, let last = onlineLastSearchOutcome,
           Date().timeIntervalSince1970 - onlineLastSearchAt < 300 {
            DiagLog.log("online", "search cache hit q=\(kw) tracks=\(last.tracks.count)")
            return last
        }
        let t0 = Date()
        DiagLog.log("online", "search start q=\(kw) enabled=\(cfg.enabledSources.count)")
        var lastLogged = -1
        let outcome = await OnlineLxRuntime.shared.search(keyword: kw, sources: cfg.sources, quality: cfg.quality) { progress in
            onProgress?(progress)
            if progress.completed != lastLogged {
                lastLogged = progress.completed
                DiagLog.log("online", "progress q=\(kw) \(progress.completed)/\(progress.total) tracks=\(progress.tracks.count) errors=\(progress.errors.count)")
            }
        }
        onlineLastSearchQuery = kw
        onlineLastSearchOutcome = outcome
        onlineLastSearchAt = Date().timeIntervalSince1970
        let took = Int(Date().timeIntervalSince(t0) * 1000)
        DiagLog.log("online", "search done q=\(kw) tracks=\(outcome.tracks.count) errors=\(outcome.errors.count) took=\(took)ms")
        return outcome
    }

    /// 2.3.10：打开在线搜索页就预加载已启用的 LX 脚本（并行竞速 + 磁盘缓存），和用户输入时间重叠；
    /// 真正点搜索时多数源已经 boot 完，只等 search provider。
    func preloadOnlineSources() {
        let cfg = onlineSources
        guard cfg.enabled else { return }
        let sources = cfg.sources
        Task { @MainActor in
            let t0 = Date()
            let (loaded, errors) = await OnlineLxRuntime.shared.loadEnabled(sources)
            let took = Int(Date().timeIntervalSince(t0) * 1000)
            DiagLog.log("online", "preload loaded=\(loaded.count) errors=\(errors.count) took=\(took)ms")
        }
    }

    @MainActor
    func resolveOnline(_ track: OnlineSearchTrack) async throws -> OnlineResolvedTrack {
        let cfg = onlineSources
        guard cfg.enabled else { throw LxRuntimeError.message("在线搜索未开启：到 设置 → 在线音乐源 打开") }
        return try await OnlineLxRuntime.shared.resolve(track: track, sources: cfg.sources, quality: cfg.quality)
    }

    /// 试听：临时 `lx:` 歌曲，用解析好的直链直接 AVPlayer 播放；不改云盘队列、不写库 / 本地音乐 / 最近播放。
    @MainActor
    func playOnline(track: OnlineSearchTrack, resolved: OnlineResolvedTrack) {
        // track.key 已经是 `lx:<sourceId>:<platform>:<id>`（sourceId 本身以 lx- 开头）；不要再拼 "lx:"。
        let songID = track.key
        let ext = resolved.format.isEmpty ? "m4a" : resolved.format
        var fileName = track.name
        if (fileName as NSString).pathExtension.isEmpty { fileName += "." + ext }
        var song = Song(id: songID, name: fileName, size: 0)
        song.title = track.name
        song.artist = track.artist.isEmpty ? nil : track.artist

        var headers = ["User-Agent": OnlineLxSupport.userAgent]
        if !resolved.referer.isEmpty { headers["Referer"] = resolved.referer }
        onlineStreamURLs[song.id] = resolved.url
        onlineStreamHeaders[song.id] = headers
        playOnlineSong(song, url: resolved.url)
        isPlayerPresented = true
        DiagLog.log("online", "play " + track.platform + " " + track.name + " " + resolved.qualityLabel + " " + resolved.format)

        // 可选：把搜索结果封面下载到内存给播放页用（失败不影响试听；不写云盘 / 设备库）。
        if !track.picUrl.isEmpty, let u = URL(string: track.picUrl) {
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let (data, _) = try? await URLSession.shared.data(from: u),
                   let img = UIImage(data: data), self.currentSong?.id == songID {
                    self.currentCover = img
                    self.currentCoverTint = img.dominantTint ?? Color(hex: 0x2B5BFF)
                    self.updateNowPlayingInfo()
                }
            }
        }
    }
}
