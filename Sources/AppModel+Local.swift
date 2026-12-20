import Foundation

// MARK: - 设备级资料：已下载 / 本地音乐 / 设备歌词层 / 最近播放解析 / 退出后的本地模式
//
// 用户确认的三端口径（2.2.0）：
// - 云盘音乐 / 我喜欢的 / 已删除：跟账号走（accounts/<key>/、owner 校验）。
// - 已下载（云盘手动下载）：设备级（downloads.json / Documents/云盘音乐下载），与当前账号库无关。
// - 本地音乐：= 下载歌曲 + 歌词（听歌入口；与「已下载」= 下载管理 / 文件 分工）。
// - 设备歌词层（已下载歌曲）：设备级（deviceLyrics.json + 音频旁 .lrc；不跟账号，退出换号仍在）。
// - 最近播放：设备级（recent.json）；展示时当前云盘库 → 已下载 → 本地音乐（下载），解析不到就过滤。

extension AppModel {

    /// 已下载到本机 → 歌词 / 偏移走设备级歌词层（不跟账号走）。
    func isDeviceOwnedSong(_ song: Song) -> Bool { isDownloaded(song) }

    var hasDeviceMedia: Bool { doneDownloadCount > 0 }

    func downloadedSidecarURL(for song: Song) -> URL? {
        guard let audio = downloadedAudioURL(for: song) else { return nil }
        return audio.deletingPathExtension().appendingPathExtension("lrc")
    }

    /// 把歌词写到下载音频旁（同名 .lrc；设备级，换号 / 退出仍在）。
    func writeLyricSidecar(for song: Song, text: String) {
        guard let side = downloadedSidecarURL(for: song) else { return }
        try? text.data(using: .utf8)?.write(to: side, options: .atomic)
    }

    func saveDeviceLyrics() {
        StoreIO.save(deviceLyrics, to: AppPaths.localLyrics)
    }

    // MARK: Local-only mode (no account; 本地音乐 + 已下载 only)

    func enterLocalOnlyMode() {
        guard authState == .loggedOut else { return }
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

    // MARK: Song catalog helpers (device-level downloads)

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

    /// 最近播放解析：当前云盘库 → 已下载；都找不到就过滤（设备级最近播放）。
    /// 云盘歌曲仍套用同名合并代表行（与旧行为一致）；下载歌曲用自身 id。
    func recentDisplaySongs(activeSongs: [Song]) -> [Song] {
        var cloudMap: [String: Song] = [:]
        for s in activeSongs where cloudMap[s.id] == nil { cloudMap[s.id] = s }
        var downloadMap: [String: Song] = [:]
        for rec in downloads where rec.state == .done { downloadMap[rec.songId] = downloadedSong(for: rec) }

        func fallback(_ item: RecentItem, in list: [Song]) -> Song? {
            list.first(where: { $0.name == item.name && $0.size == item.size })
        }

        var out: [Song] = []
        var seenRep = Set<String>()
        for item in recent {
            var song: Song?
            if let s = cloudMap[item.songId] { song = s }
            else if let s = downloadMap[item.songId] { song = s }
            else if let s = fallback(item, in: activeSongs) { song = s }
            else if let s = fallback(item, in: Array(downloadMap.values)) { song = s }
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
