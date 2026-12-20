import Foundation
import UIKit

// MARK: - 设备级资料：本地音乐 / 已下载 / 设备歌词层 / 最近播放解析 / 退出后的本地模式
//
// 用户最终确认（2.2.0，三端对齐）：
// - 云盘音乐 / 我喜欢的 / 已删除：跟账号走（accounts/<key>/、owner 校验）。
// - 本地音乐 = 云盘手动下载的歌曲（done）+ 本机导入 / 原有音频（Documents/本地音乐）+ 设备歌词；设备级、不跟账号。
// - 已下载 = 仅云盘手动下载的管理 / 文件页（设备级索引 / 文件；不依赖当前账号库）。
// - 设备歌词层（下载 / 导入）：设备级（local_lyrics.json + 同名 .lrc；不跟账号，退出换号仍在）。
// - 最近播放：设备级（recent.json）；展示时当前云盘库 → 已下载 → 本机导入，解析不到就过滤。

extension AppModel {
    static let localSongIDPrefix = "local:"

    func isLocalImportedSong(_ song: Song) -> Bool {
        localMusicFiles[song.id] != nil || song.id.hasPrefix(Self.localSongIDPrefix)
    }

    /// 已下载到本机 或 本机导入 —— 歌词 / 偏移走设备级歌词层（不跟账号走）。
    /// 在线试听（LX）歌曲也走设备层：只写设备歌词 / 设备偏移，不进账号同步 / 云盘库存。
    func isDeviceOwnedSong(_ song: Song) -> Bool {
        isDownloaded(song) || localMusicFiles[song.id] != nil || isOnlineSong(song)
    }

    /// 账号同步要排除的“设备歌曲” id：已下载到本机、本机导入、在线试听（LX）。
    /// 2.3.7 起这些歌的歌词/偏移/chosen 只留在设备层，不进共享 lyrics/lyricOffsets，也不触发账号同步。
    func deviceOwnedLyricIDs() -> Set<String> {
        var ids = Set<String>()
        for rec in downloads where rec.state == .done { ids.insert(rec.songId) }
        ids.formUnion(localMusicFiles.keys)
        ids.formUnion(onlineStreamURLs.keys)
        for id in chosenLyrics.keys where id.hasPrefix("lx:") || id.hasPrefix(Self.localSongIDPrefix) {
            ids.insert(id)
        }
        for id in lyricOffsets.keys where id.hasPrefix("lx:") || id.hasPrefix(Self.localSongIDPrefix) {
            ids.insert(id)
        }
        return ids
    }

    /// 账号层（共享名单）要同步的歌词/偏移：过滤掉所有设备歌曲。收藏不在此过滤（仍按账号）。
    func accountSyncLyrics() -> [LyricRecord] {
        let ids = deviceOwnedLyricIDs()
        return chosenLyrics.values.filter { !ids.contains($0.id) }
    }

    func accountSyncOffsets() -> [OffsetRecord] {
        let ids = deviceOwnedLyricIDs()
        return lyricOffsets.values.filter { !ids.contains($0.id) }
    }

    var localMediaCount: Int { doneDownloadCount + localSongs.count }
    var hasDeviceMedia: Bool { doneDownloadCount > 0 || !localSongs.isEmpty }

    // MARK: Sidecar .lrc

    func downloadedSidecarURL(for song: Song) -> URL? {
        guard let audio = downloadedAudioURL(for: song) else { return nil }
        return audio.deletingPathExtension().appendingPathExtension("lrc")
    }

    func localSidecarURL(for song: Song) -> URL? {
        guard let audio = localMusicFiles[song.id] else { return nil }
        return audio.deletingPathExtension().appendingPathExtension("lrc")
    }

    /// 找到与音频同名的 .lrc（不区分 .lrc / .LRC）。
    func existingSidecarURL(forAudio url: URL) -> URL? {
        let lower = url.deletingPathExtension().appendingPathExtension("lrc")
        if AppPaths.fm.fileExists(atPath: lower.path) { return lower }
        let upper = url.deletingPathExtension().appendingPathExtension("LRC")
        if AppPaths.fm.fileExists(atPath: upper.path) { return upper }
        return nil
    }

    /// 把歌词写到音频旁（下载 / 本机导入都适用；设备级，换号 / 退出仍在）。
    func writeLyricSidecar(for song: Song, text: String) {
        let audio: URL? = localMusicFiles[song.id] ?? downloadedAudioURL(for: song)
        guard let audio else { return }
        let side = audio.deletingPathExtension().appendingPathExtension("lrc")
        try? text.data(using: .utf8)?.write(to: side, options: .atomic)
    }

    func saveDeviceLyrics() {
        StoreIO.save(deviceLyrics, to: AppPaths.localLyrics)
    }

    // MARK: Local imported audio (Documents/本地音乐)

    /// 扫描 Documents/本地音乐 下的音频（递归）；稳定 id = local:<md5(相对路径)>。
    /// 同名 .lrc 读入设备 auto 层（仅当设备层还没有 chosen / auto 时）。
    func refreshLocalMusic() {
        let fm = AppPaths.fm
        let root = AppPaths.localMusicDir
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        let rootPath = root.standardizedFileURL.path
        var entries: [(rel: String, url: URL, size: Int64)] = []
        if let en = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                  options: [.skipsHiddenFiles]) {
            for case let url as URL in en {
                let ext = url.pathExtension.lowercased()
                guard AudioSupport.extensions.contains(ext) else { continue }
                let path = url.standardizedFileURL.path
                let rel = path.hasPrefix(rootPath + "/") ? String(path.dropFirst(rootPath.count + 1)) : url.lastPathComponent
                let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                guard size > 0 else { continue }
                entries.append((rel, url, size))
            }
        }
        entries.sort { $0.rel.localizedStandardCompare($1.rel) == .orderedAscending }
        var list: [Song] = []
        var map: [String: URL] = [:]
        for e in entries {
            let id = Self.localSongIDPrefix + CryptoSupport.md5Hex(Data(e.rel.utf8))
            list.append(Song(id: id, name: e.url.lastPathComponent, size: e.size))
            map[id] = e.url
        }
        localSongs = list
        localMusicFiles = map

        var changed = false
        for song in list {
            guard deviceLyrics.chosen[song.id] == nil, deviceLyrics.auto[song.id] == nil,
                  let audio = map[song.id],
                  let side = existingSidecarURL(forAudio: audio),
                  let text = try? String(contentsOf: side, encoding: .utf8),
                  LyricsLogic.usable(text) else { continue }
            deviceLyrics.auto[song.id] = LyricRecord(id: song.id, text: text, updatedAt: nowMillis())
            changed = true
        }
        if changed { saveDeviceLyrics() }
    }

    /// 从「文件」/ 文件选择器导入音频到 Documents/本地音乐；同名 .lrc 一并复制。
    @discardableResult
    func importLocalMusic(from urls: [URL]) -> Int {
        let fm = AppPaths.fm
        try? fm.createDirectory(at: AppPaths.localMusicDir, withIntermediateDirectories: true)
        var copied = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.lowercased()
            guard AudioSupport.extensions.contains(ext) else { continue }
            let baseName = sanitizeFileName(url.lastPathComponent)
            let stem = (baseName as NSString).deletingPathExtension
            var name = baseName
            var dest = AppPaths.localMusicDir.appendingPathComponent(name)
            var n = 2
            while fm.fileExists(atPath: dest.path) {
                name = "\(stem) (\(n)).\(ext)"
                dest = AppPaths.localMusicDir.appendingPathComponent(name)
                n += 1
            }
            do {
                try fm.copyItem(at: url, to: dest)
                copied += 1
            } catch {
                DiagLog.log("local", "import fail \(url.lastPathComponent): \(error.localizedDescription)")
                continue
            }
            if let srcLrc = existingSidecarURL(forAudio: url) {
                let destLrc = dest.deletingPathExtension().appendingPathExtension("lrc")
                try? fm.copyItem(at: srcLrc, to: destLrc)
            }
        }
        refreshLocalMusic()
        rebuildDisplay()
        if copied > 0 {
            DiagLog.log("local", "imported \(copied) files total=\(localSongs.count)")
            showToast("已导入 \(copied) 首到本地音乐")
        } else if !urls.isEmpty {
            showToast("没有导入成功（仅支持 mp3 / flac / m4a 等音频）", isError: true)
        }
        return copied
    }

    /// 从本机删掉一首导入的本地音乐（连同 .lrc、设备歌词、最近播放项）。
    func deleteLocalSong(_ song: Song) {
        guard let url = localMusicFiles[song.id] else { return }
        if currentSong?.id == song.id { stopPlayback(clearCurrent: true) }
        try? AppPaths.fm.removeItem(at: url)
        let side = url.deletingPathExtension().appendingPathExtension("lrc")
        try? AppPaths.fm.removeItem(at: side)
        deviceLyrics.chosen.removeValue(forKey: song.id)
        deviceLyrics.auto.removeValue(forKey: song.id)
        deviceLyrics.offsets.removeValue(forKey: song.id)
        saveDeviceLyrics()
        recent.removeAll { $0.songId == song.id }
        StoreIO.save(recent, to: AppPaths.recent)
        refreshLocalMusic()
        rebuildDisplay()
        showToast("已从本机移除")
        DiagLog.log("local", "removed imported \(song.name)")
    }

    // MARK: Local-only mode (no account; 本地音乐 + 已下载 only)

    func enterLocalOnlyMode() {
        guard authState == .loggedOut else { return }
        refreshLocalMusic()
        isLocalOnlyMode = true
        page = .localMusic
        searchText = ""
        rebuildDisplay()
    }

    func exitLocalOnlyMode() {
        if currentSong != nil { stopPlayback(clearCurrent: true) }
        isLocalOnlyMode = false
        page = .library
        searchText = ""
        rebuildDisplay()
    }

    // MARK: Song catalog helpers (device-level sources)

    /// 已下载记录 → 曲目（优先当前云盘库里的同一首，拿 artist/title 等；否则用记录里的 name/size fallback）。
    func downloadedSong(for rec: DownloadRecord) -> Song {
        if let s = songs.first(where: { $0.id == rec.songId }) { return s }
        return Song(id: rec.songId, name: rec.name, size: rec.size)
    }

    /// 已下载（完成）的曲目，按下载完成时间新→旧。设备级：不依赖当前账号曲库。
    func downloadedDoneSongs() -> [Song] {
        downloads.filter { $0.state == .done }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map { downloadedSong(for: $0) }
    }

    /// 本地音乐 = 已下载完成 + 本机导入（默认：下载新→旧，再按文件名）。
    func localMusicSongs() -> [Song] {
        downloadedDoneSongs() + localSongs
    }

    /// 最近播放解析：当前云盘库 → 已下载 → 本机导入；都找不到就过滤（设备级最近播放）。
    /// 云盘歌曲仍套用同名合并代表行（与旧行为一致）；下载 / 导入歌曲用自身 id。
    func recentDisplaySongs(activeSongs: [Song]) -> [Song] {
        var cloudMap: [String: Song] = [:]
        for s in activeSongs where cloudMap[s.id] == nil { cloudMap[s.id] = s }
        var downloadMap: [String: Song] = [:]
        for rec in downloads where rec.state == .done { downloadMap[rec.songId] = downloadedSong(for: rec) }
        var localMap: [String: Song] = [:]
        for s in localSongs { localMap[s.id] = s }

        func fallback(_ item: RecentItem, in list: [Song]) -> Song? {
            list.first(where: { $0.name == item.name && $0.size == item.size })
        }

        var out: [Song] = []
        var seenRep = Set<String>()
        for item in recent {
            var song: Song?
            if let s = cloudMap[item.songId] { song = s }
            else if let s = downloadMap[item.songId] { song = s }
            else if let s = localMap[item.songId] { song = s }
            else if let s = fallback(item, in: activeSongs) { song = s }
            else if let s = fallback(item, in: Array(downloadMap.values)) { song = s }
            else if let s = fallback(item, in: localSongs) { song = s }
            guard let found = song else { continue }
            let isCloud = cloudMap[found.id] != nil
            let repId = isCloud ? (plan.localRepByRawId[found.id] ?? found.id) : found.id
            if seenRep.insert(repId).inserted {
                if isCloud, let rep = cloudMap[repId] { out.append(rep) }
                else { out.append(found) }
            }
        }
        return out
    }
}
