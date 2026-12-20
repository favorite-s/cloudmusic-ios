import Foundation

extension AppModel {

    // MARK: - Paths / lookup

    func sanitizeFileName(_ name: String) -> String {
        var s = name
        for bad in ["/", "\\", ":", "\u{0}"] {
            s = s.replacingOccurrences(of: bad, with: "_")
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s == "." || s == ".." { s = "download-\(nowMillis()).mp3" }
        return s
    }

    func downloadFileURL(for record: DownloadRecord) -> URL? {
        let fileName = (record.fileName?.isEmpty == false ? record.fileName! : sanitizeFileName(SongName.clean(record.name)))
        let url = AppPaths.downloadsDir.appendingPathComponent(fileName)
        return AppPaths.exists(url) ? url : nil
    }

    func downloadedAudioURL(for song: Song) -> URL? {
        guard let rec = downloadRecord(for: song.id), rec.state == .done else { return nil }
        return downloadFileURL(for: rec)
    }

    func cachedAudioURL(for song: Song) -> URL? {
        guard !accountKey.isEmpty else { return nil }
        let ext = song.fileExtension.isEmpty ? "audio" : song.fileExtension
        let f = AppPaths.audioDir(accountKey).appendingPathComponent(AppPaths.safeFileStem(song.id) + "." + ext)
        if AppPaths.exists(f) && AppPaths.fileSize(f) > 0 { return f }
        return nil
    }

    /// 本地优先：手动下载 → 本机导入的本地音乐 → 自动滚动缓存。
    func localAudioURL(for song: Song) -> URL? {
        if let d = downloadedAudioURL(for: song) { return d }
        if let u = localMusicFiles[song.id], AppPaths.exists(u) { return u }
        return cachedAudioURL(for: song)
    }

    private func downloadPartsDir(songId: String) -> URL {
        AppPaths.downloadPartsDir.appendingPathComponent("dl-\(AppPaths.safeFileStem(songId))")
    }

    private func cachePartsDir(songId: String) -> URL {
        let key = String(accountKey.prefix(8))
        return AppPaths.downloadPartsDir.appendingPathComponent("cache-\(AppPaths.safeKey(key))-\(AppPaths.safeFileStem(songId))")
    }

    private func chooseDownloadFileName(for song: Song) -> String {
        let base = sanitizeFileName(SongName.clean(song.name))
        let ext = (base as NSString).pathExtension
        let stem = ext.isEmpty ? base : String(base.dropLast(ext.count + 1))
        let collision = downloads.contains { $0.songId != song.id && ($0.fileName ?? SongName.clean($0.name)) == base }
        let diskCollision = AppPaths.exists(AppPaths.downloadsDir.appendingPathComponent(base))
        if collision || diskCollision {
            let short = String(song.id.prefix(6))
            return ext.isEmpty ? "\(stem)_\(short)" : "\(stem)_\(short).\(ext)"
        }
        return base
    }

    private func upsertDownload(_ record: DownloadRecord) {
        if let idx = downloads.firstIndex(where: { $0.songId == record.songId }) {
            downloads[idx] = record
        } else {
            downloads.append(record)
        }
    }

    // MARK: - Manual downloads

    func handleDownloadButton(_ song: Song) {
        if isLocalImportedSong(song) {
            showToast("本机导入的歌曲已在「本地音乐」")
            return
        }
        if let rec = downloadRecord(for: song.id) {
            switch rec.state {
            case .done:
                showToast("已下载，可在「已下载」查看")
            case .downloading, .queued:
                pauseDownload(songId: song.id)
            case .paused, .failed:
                resumeDownload(songId: song.id)
            }
        } else {
            startDownload(song: song)
        }
    }

    func startDownload(song: Song, existing: DownloadRecord? = nil) {
        guard authState == .loggedIn else { showToast("请先登录天翼云盘", isError: true); return }
        guard song.size > 0 else { showToast("歌曲大小未知，无法下载", isError: true); return }
        let fileName: String
        if let f = existing?.fileName, !f.isEmpty {
            fileName = f
        } else if let f = downloadRecord(for: song.id)?.fileName, !f.isEmpty {
            fileName = f
        } else {
            fileName = chooseDownloadFileName(for: song)
        }
        let dest = AppPaths.downloadsDir.appendingPathComponent(fileName)
        let rec = DownloadRecord(songId: song.id, name: song.name, size: song.size,
                                 state: .downloading, received: existing?.received ?? 0,
                                 updatedAt: nowMillis(), error: nil, fileName: fileName)
        upsertDownload(rec)
        StoreIO.save(downloads, to: AppPaths.downloads)

        let token = (downloadTokens[song.id] ?? 0) + 1
        downloadTokens[song.id] = token
        let dl = AudioDownloader(jobId: "dl-\(song.id)", song: song,
                                 destination: dest, partsDir: downloadPartsDir(songId: song.id))
        dl.onProgress = { [weak self] bytes in
            guard let self, self.downloadTokens[song.id] == token else { return }
            self.updateDownloadProgress(songId: song.id, received: bytes)
        }
        dl.onComplete = { [weak self] error in
            guard let self, self.downloadTokens[song.id] == token else { return }
            self.manualDownloaders.removeValue(forKey: song.id)
            self.finishDownload(songId: song.id, error: error)
        }
        manualDownloaders[song.id] = dl
        dl.start()
        DiagLog.log("download", "start \(song.name) bytes=\(song.size) name=\(fileName)")
        showToast("开始下载：\(displayTitle(song))")
    }

    private func updateDownloadProgress(songId: String, received: Int64) {
        guard let idx = downloads.firstIndex(where: { $0.songId == songId }) else { return }
        if downloads[idx].received == received { return }
        downloads[idx].received = received
        downloads[idx].updatedAt = nowMillis()
        StoreIO.save(downloads, to: AppPaths.downloads)
    }

    private func finishDownload(songId: String, error: Error?) {
        guard let idx = downloads.firstIndex(where: { $0.songId == songId }) else { return }
        if let error {
            if error is CancellationError { return }
            downloads[idx].state = .failed
            downloads[idx].error = error.localizedDescription
            downloads[idx].updatedAt = nowMillis()
            StoreIO.save(downloads, to: AppPaths.downloads)
            refreshCacheStats()
            let name = displayTitle(Song(id: downloads[idx].songId, name: downloads[idx].name, size: downloads[idx].size))
            showToast("下载失败：\(name) · \(error.localizedDescription)", isError: true)
            DiagLog.log("download", "fail \(downloads[idx].name): \(error.localizedDescription)")
            return
        }
        downloads[idx].state = .done
        downloads[idx].received = downloads[idx].size
        downloads[idx].error = nil
        downloads[idx].updatedAt = nowMillis()
        StoreIO.save(downloads, to: AppPaths.downloads)
        refreshCacheStats()
        if page == .localMusic || page == .downloaded { rebuildDisplay() }
        let rec = downloads[idx]
        let song = songs.first(where: { $0.id == rec.songId })
            ?? Song(id: rec.songId, name: rec.name, size: rec.size)
        let name = displayTitle(song)
        showToast("下载完成：\(name)")
        DiagLog.log("download", "done \(rec.name) file=\(rec.fileName ?? "-")")
        // 下载歌曲配歌词：设备级歌词层（换号 / 退出仍保留）；同时后台准备封面设备副本。
        prepareDeviceLyricsAfterDownload(song: song)
        Task { @MainActor in
            _ = await CoverStore.shared.load(song)
        }
    }

    func pauseDownload(songId: String) {
        guard let idx = downloads.firstIndex(where: { $0.songId == songId }),
              downloads[idx].state == .downloading || downloads[idx].state == .queued else { return }
        downloads[idx].state = .paused
        downloads[idx].updatedAt = nowMillis()
        StoreIO.save(downloads, to: AppPaths.downloads)
        downloadTokens[songId] = (downloadTokens[songId] ?? 0) + 1
        manualDownloaders.removeValue(forKey: songId)?.pause()
        showToast("已暂停下载")
        DiagLog.log("download", "pause \(downloads[idx].name)")
    }

    func resumeDownload(songId: String) {
        guard let rec = downloadRecord(for: songId) else { return }
        guard rec.state == .paused || rec.state == .failed else { return }
        let song = songs.first(where: { $0.id == songId })
            ?? Song(id: rec.songId, name: rec.name, size: rec.size)
        startDownload(song: song, existing: rec)
    }

    func cancelDownload(songId: String) {
        downloadTokens[songId] = (downloadTokens[songId] ?? 0) + 1
        manualDownloaders.removeValue(forKey: songId)?.cancelAndClean()
        AudioDownloader.cleanParts(downloadPartsDir(songId: songId))
        downloads.removeAll { $0.songId == songId }
        StoreIO.save(downloads, to: AppPaths.downloads)
        refreshCacheStats()
        showToast("已取消下载")
        DiagLog.log("download", "cancel \(songId)")
    }

    /// 删除一条下载记录及其文件（若存在）；用于长按删除、从曲库删除等。
    func removeDownload(for song: Song, deleteFile: Bool = true) {
        let id = song.id
        downloadTokens[id] = (downloadTokens[id] ?? 0) + 1
        manualDownloaders.removeValue(forKey: id)?.cancelAndClean()
        AudioDownloader.cleanParts(downloadPartsDir(songId: id))
        if let idx = downloads.firstIndex(where: { $0.songId == id }) {
            let rec = downloads[idx]
            if deleteFile {
                if let url = downloadFileURL(for: rec) { try? AppPaths.fm.removeItem(at: url) }
            }
            downloads.remove(at: idx)
            StoreIO.save(downloads, to: AppPaths.downloads)
        }
        refreshCacheStats()
        if page == .localMusic || page == .downloaded { rebuildDisplay() }
    }

    func pauseAllDownloadersForLogout() {
        for (id, dl) in manualDownloaders {
            dl.pause()
            downloadTokens[id] = (downloadTokens[id] ?? 0) + 1
        }
        manualDownloaders.removeAll()
        for idx in downloads.indices where downloads[idx].state == .downloading || downloads[idx].state == .queued {
            downloads[idx].state = .paused
        }
        StoreIO.save(downloads, to: AppPaths.downloads)
        for (id, dl) in cacheDownloaders {
            cacheTokens[id] = (cacheTokens[id] ?? 0) + 1
            dl.pause()
        }
        cacheDownloaders.removeAll()
    }

    // MARK: - Auto cache (rolling)

    func cacheCurrentIfNeeded() {
        guard settings.preload, authState == .loggedIn, let song = currentSong else { return }
        // 切歌后暂停其它歌的缓存任务（分块保留，下次继续）。
        for (id, dl) in cacheDownloaders where id != song.id {
            cacheTokens[id] = (cacheTokens[id] ?? 0) + 1
            dl.pause()
            cacheDownloaders.removeValue(forKey: id)
        }
        startCacheJobIfNeeded(song)
        prefetchNextCacheIfNeeded()
        trimAudioCache()
    }

    private func prefetchNextCacheIfNeeded() {
        guard settings.preload, playMode != .one, let next = peekNextSong() else { return }
        if next.id == currentSong?.id { return }
        startCacheJobIfNeeded(next)
    }

    private func startCacheJobIfNeeded(_ song: Song) {
        guard settings.preload, authState == .loggedIn else { return }
        guard cachedAudioURL(for: song) == nil, downloadedAudioURL(for: song) == nil else { return }
        guard cacheDownloaders[song.id] == nil else { return }
        let limit = Int64(settings.cacheLimitMB) * 1024 * 1024
        guard limit > 0, song.size > 0, song.size <= limit else { return }
        let ext = song.fileExtension.isEmpty ? "audio" : song.fileExtension
        let dest = AppPaths.audioDir(accountKey).appendingPathComponent(AppPaths.safeFileStem(song.id) + "." + ext)
        let token = (cacheTokens[song.id] ?? 0) + 1
        cacheTokens[song.id] = token
        let dl = AudioDownloader(jobId: "cache-\(song.id)", song: song,
                                 destination: dest, partsDir: cachePartsDir(songId: song.id))
        dl.onProgress = { _ in }
        dl.onComplete = { [weak self] error in
            guard let self, self.cacheTokens[song.id] == token else { return }
            self.cacheDownloaders.removeValue(forKey: song.id)
            if let error, !(error is CancellationError) {
                DiagLog.log("cache", "fail \(song.name): \(error.localizedDescription)")
            } else if error == nil {
                DiagLog.log("cache", "done \(song.name) \(Format.size(song.size))")
                self.trimAudioCache()
                self.refreshCacheStats()
                if self.currentSong?.id == song.id { self.locatingCacheHintIfNeeded(song) }
            }
        }
        cacheDownloaders[song.id] = dl
        dl.start()
    }

    private func locatingCacheHintIfNeeded(_ song: Song) {
        // 当前歌刚好缓存完成：若下一首还没缓存，可顺手补上（不会继续级联）。
        guard settings.preload, currentSong?.id == song.id else { return }
        if let next = peekNextSong(), next.id != song.id, next.id != currentSong?.id {
            startCacheJobIfNeeded(next)
        }
    }

    func trimAudioCache() {
        guard !accountKey.isEmpty else { return }
        let limit = Int64(settings.cacheLimitMB) * 1024 * 1024
        guard limit > 0 else { return }
        let dir = AppPaths.audioDir(accountKey)
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let urls = try? AppPaths.fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys),
                                                              options: [.skipsHiddenFiles]) else { return }
        var items: [(URL, Date, Int64)] = []
        for url in urls {
            guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true else { continue }
            items.append((url, v.contentModificationDate ?? Date.distantPast, Int64(v.fileSize ?? 0)))
        }
        var total = items.reduce(Int64(0)) { $0 + $1.2 }
        if total <= limit { return }
        items.sort { $0.1 < $1.1 }
        let protectedStem = currentSong.map { AppPaths.safeFileStem($0.id) }
        var removed = 0
        for item in items {
            if total <= limit { break }
            let stem = item.0.deletingPathExtension().lastPathComponent
            if stem == protectedStem { continue }
            if cacheDownloaders[stem] != nil { continue }
            if (try? AppPaths.fm.removeItem(at: item.0)) != nil {
                total -= item.2
                removed += 1
            }
        }
        if removed > 0 { DiagLog.log("cache", "trim removed=\(removed) left=\(Format.size(total)) limit=\(settings.cacheLimitMB)MB") }
    }

    func removeCachedAudio(for song: Song) {
        let ext = song.fileExtension.isEmpty ? "audio" : song.fileExtension
        let f = AppPaths.audioDir(accountKey).appendingPathComponent(AppPaths.safeFileStem(song.id) + "." + ext)
        try? AppPaths.fm.removeItem(at: f)
        cacheTokens[song.id] = (cacheTokens[song.id] ?? 0) + 1
        if let dl = cacheDownloaders.removeValue(forKey: song.id) { dl.pause() }
        AudioDownloader.cleanParts(cachePartsDir(songId: song.id))
        trimAudioCache()
        refreshCacheStats()
    }

    // MARK: - Clearing caches

    func clearAudioCache() {
        for (id, dl) in cacheDownloaders {
            cacheTokens[id] = (cacheTokens[id] ?? 0) + 1
            dl.pause()
        }
        cacheDownloaders.removeAll()
        let dir = AppPaths.audioDir(accountKey)
        if let files = try? AppPaths.fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files { try? AppPaths.fm.removeItem(at: f) }
        }
        if let parts = try? AppPaths.fm.contentsOfDirectory(at: AppPaths.downloadPartsDir, includingPropertiesForKeys: nil) {
            for p in parts where p.lastPathComponent.hasPrefix("cache-") {
                try? AppPaths.fm.removeItem(at: p)
            }
        }
        refreshCacheStats()
        showToast("已清空歌曲缓存（手动下载保留）")
        DiagLog.log("cache", "clear audio")
    }

    func clearCoverCache() {
        let dir = AppPaths.coverDir(accountKey)
        if let files = try? AppPaths.fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files { try? AppPaths.fm.removeItem(at: f) }
        }
        CoverStore.shared.clearMemory()
        refreshCacheStats()
        showToast("已清空封面缓存")
        DiagLog.log("cache", "clear covers")
    }

    func clearDownloadCache() {
        for (id, dl) in manualDownloaders {
            downloadTokens[id] = (downloadTokens[id] ?? 0) + 1
            dl.cancelAndClean()
        }
        manualDownloaders.removeAll()
        for rec in downloads {
            if let url = downloadFileURL(for: rec) { try? AppPaths.fm.removeItem(at: url) }
        }
        downloads.removeAll()
        StoreIO.save(downloads, to: AppPaths.downloads)
        if let files = try? AppPaths.fm.contentsOfDirectory(at: AppPaths.downloadsDir, includingPropertiesForKeys: nil) {
            for f in files { try? AppPaths.fm.removeItem(at: f) }
        }
        if let parts = try? AppPaths.fm.contentsOfDirectory(at: AppPaths.downloadPartsDir, includingPropertiesForKeys: nil) {
            for p in parts where p.lastPathComponent.hasPrefix("dl-") {
                try? AppPaths.fm.removeItem(at: p)
            }
        }
        refreshCacheStats()
        showToast("已清空下载缓存")
        DiagLog.log("cache", "clear downloads")
    }

    func clearDiagnostics() {
        DiagLog.clear()
        refreshCacheStats()
        showToast("已清空诊断日志")
    }

    func exportDiagnostics() {
        if let url = DiagLog.export() {
            exportedFile = ExportedFile(url: url)
            refreshCacheStats()
            showToast("诊断日志已导出")
        } else {
            showToast("诊断日志导出失败", isError: true)
        }
    }

    // MARK: - Cache stats

    private func countFiles(in dir: URL, extensions: Set<String>? = nil) -> (files: Int, bytes: Int64) {
        guard let en = AppPaths.fm.enumerator(at: dir,
                                              includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                              options: [.skipsHiddenFiles]) else { return (0, 0) }
        var files = 0
        var bytes: Int64 = 0
        for case let url as URL in en {
            guard let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  v.isRegularFile == true else { continue }
            if let exts = extensions, !exts.contains(url.pathExtension.lowercased()) { continue }
            files += 1
            bytes += Int64(v.fileSize ?? 0)
        }
        return (files, bytes)
    }

    func refreshCacheStats() {
        var stats = CacheStats()
        if !accountKey.isEmpty {
            let meta = countFiles(in: AppPaths.metaDir(accountKey), extensions: ["lrc"])
            stats.lyricFiles = meta.files
            stats.lyricBytes = meta.bytes
            let covers = countFiles(in: AppPaths.coverDir(accountKey), extensions: ["img"])
            stats.coverFiles = covers.files
            stats.coverBytes = covers.bytes
            let audio = countFiles(in: AppPaths.audioDir(accountKey))
            stats.audioFiles = audio.files
            stats.audioBytes = audio.bytes
        }
        let dl = countFiles(in: AppPaths.downloadsDir)
        stats.downloadFiles = dl.files
        stats.downloadBytes = dl.bytes
        stats.logBytes = AppPaths.fileSize(AppPaths.logFile) + AppPaths.fileSize(AppPaths.logRotated)
        cacheStats = stats
        cacheRevision &+= 1
    }
}
