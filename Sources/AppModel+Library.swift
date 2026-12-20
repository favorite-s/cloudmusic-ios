import Foundation

extension AppModel {

    // MARK: - Scanning

    private struct FolderScanResult {
        let files: [CloudFile]
        let folders: [CloudFile]
        let pages: Int
        let error: String?
        let sessionExpired: Bool
    }

    /// 递归扫描云盘根目录（-11）下的所有文件夹。任何一页失败都不覆盖旧曲库。
    func scan() async {
        guard authState == .loggedIn, !accountKey.isEmpty else {
            showToast("请先登录天翼云盘")
            return
        }
        guard !isScanning else { return }
        isScanning = true
        scanFailed = false
        scanPages = 0
        scanFound = 0
        scanFolders = 0
        scanMessage = "正在读取云盘目录…"
        scanGeneration &+= 1
        let gen = scanGeneration
        let keyAtStart = accountKey
        // 边扫边出：先清空列表，每读完一个文件夹就刷新；失败时恢复这一份旧曲库。
        scanBackupSongs = songs
        songs = []
        rebuildDisplay()

        let started = Date()
        DiagLog.log("scan", "start account=\(accountKey.prefix(8))… songsBefore=\(scanBackupSongs?.count ?? 0)")

        var found: [String: Song] = [:]
        var foundOrder: [String] = []
        var queued = Set<String>(["-11"])
        var queue: [String] = ["-11"]
        var pages = 0
        var folders = 0
        var hadError = false
        var sessionExpired = false
        var errorText = ""

        let pageSize = 60
        let minSize: Int64 = 2 * 1024 * 1024
        let maxSize: Int64 = 150 * 1024 * 1024

        while !queue.isEmpty && gen == scanGeneration {
            let batch = Array(queue.prefix(4))
            queue.removeFirst(batch.count)

            let results: [FolderScanResult] = await withTaskGroup(of: FolderScanResult.self) { group in
                for folderId in batch {
                    group.addTask { @MainActor [weak self] in
                        guard let self else {
                            return FolderScanResult(files: [], folders: [], pages: 0, error: "已取消", sessionExpired: false)
                        }
                        return await self.scanFolder(folderId, pageSize: pageSize)
                    }
                }
                var collected: [FolderScanResult] = []
                for await r in group { collected.append(r) }
                return collected
            }
            if gen != scanGeneration { return }

            for result in results {
                folders += 1
                pages += result.pages
                if let err = result.error {
                    hadError = true
                    if errorText.isEmpty { errorText = err }
                    if result.sessionExpired { sessionExpired = true }
                } else {
                    for folder in result.folders {
                        if queued.insert(folder.id).inserted { queue.append(folder.id) }
                    }
                    for file in result.files {
                        guard AudioSupport.isSupported(file.name) else { continue }
                        guard file.size >= minSize && file.size <= maxSize else { continue }
                        if found[file.id] == nil {
                            found[file.id] = Song(id: file.id, name: file.name, size: file.size)
                            foundOrder.append(file.id)
                        }
                    }
                }
                scanFolders = folders
                scanPages = pages
                scanFound = found.count
                scanMessage = "正在扫描… 已发现 \(found.count) 首"
                // 边扫边出：实时把已发现的歌放进当前列表，不必等整次扫描结束。
                songs = foundOrder.compactMap { found[$0] }
                rebuildDisplay()
            }
            if settings.verboseLog {
                DiagLog.log("scan", "batch folders=\(folders) pages=\(pages) found=\(found.count) queue=\(queue.count) hadError=\(hadError)")
            }
            if hadError { break }
        }

        guard gen == scanGeneration else { return }

        if hadError {
            // 扫描失败：把“边扫边出”期间替换掉的列表恢复成旧曲库，且不落盘。
            songs = scanBackupSongs ?? []
            scanBackupSongs = nil
            rebuildDisplay()
            isScanning = false
            scanFailed = true
            scanFound = songs.count
            scanMessage = "扫描未完整（\(errorText)），已恢复原曲库，可再扫描一次"
            DiagLog.log("scan", "incomplete: \(errorText) found=\(found.count) pages=\(pages) restored=\(songs.count)")
            if sessionExpired {
                handleSessionExpired()
            } else {
                showToast("扫描未完整：\(errorText)。原曲库已保留", isError: true)
            }
            return
        }

        let ordered = foundOrder.compactMap { found[$0] }
        songs = ordered
        scanBackupSongs = nil
        scanFound = ordered.count
        isScanning = false
        scanFailed = false
        scanMessage = "扫描完成，共 \(ordered.count) 首"
        // 云盘曲库按账号保存；退出后保留在 accounts/<key>/，换号互不可见。
        StoreIO.save(songs, to: AppPaths.libraryFile(keyAtStart))
        let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
        DiagLog.log("scan", "done songs=\(ordered.count) pages=\(pages) folders=\(folders) took=\(seconds)s")

        if let cur = currentSong, !ordered.contains(where: { $0.id == cur.id }) {
            stopPlayback(clearCurrent: true)
        }
        rebuildDisplay()
        restorePlaybackIfNeeded()
        locateCurrentIfPossible()
        refreshCacheStats()
        // B：全盘扫描刚结束，顺手做一次轻量目录刷新（通常无新增；只增改不删）。
        scheduleCloudFolderRefresh(reason: "scan", force: true)
        showToast(ordered.isEmpty ? "扫描完成，云盘里没有找到可播放的音乐" : "扫描完成，共 \(ordered.count) 首")
        scheduleSync(delay: 0.4)
    }

    private func scanFolder(_ folderId: String, pageSize: Int) async -> FolderScanResult {
        var allFiles: [CloudFile] = []
        var allFolders: [CloudFile] = []
        var page = 1
        var pages = 0
        while page <= 200 {
            if Task.isCancelled { break }
            do {
                let r = try await CloudClient.shared.listFolder(folderId: folderId, pageNum: page, pageSize: pageSize)
                pages += 1
                allFiles.append(contentsOf: r.files.filter { !$0.isFolder })
                allFolders.append(contentsOf: r.folders)
                let got = r.files.count + r.folders.count
                if let count = r.count, page * pageSize >= count { break }
                if got < pageSize { break }
                page += 1
            } catch let e as CloudError {
                return FolderScanResult(files: allFiles, folders: allFolders, pages: pages,
                                        error: e.localizedDescription, sessionExpired: e.isSessionExpired)
            } catch {
                return FolderScanResult(files: allFiles, folders: allFolders, pages: pages,
                                        error: error.localizedDescription, sessionExpired: false)
            }
        }
        return FolderScanResult(files: allFiles, folders: allFolders, pages: pages, error: nil, sessionExpired: false)
    }

    // MARK: - Sorting

    func setSortMode(_ mode: Int) {
        guard (0...3).contains(mode) else { return }
        settings.sortMode = mode
        rebuildDisplay()
        locateCurrentIfPossible()
    }

    // MARK: - Favorites

    func toggleFavorite(_ song: Song) {
        if isLocalImportedSong(song) {
            showToast("本机导入的音频不参与云盘收藏")
            return
        }
        let matched = favorites.filter { SyncLogic.favoriteMatched($0, song: song) }
        let now = nowMillis()
        if !matched.isEmpty {
            favorites.removeAll { SyncLogic.favoriteMatched($0, song: song) }
            for item in matched {
                let tomb = FavoriteTombstone(songId: item.songId, name: item.name, size: item.size, removedAt: now)
                favoriteRemoved.removeAll { $0.key == tomb.key }
                favoriteRemoved.append(tomb)
            }
            showToast("已取消收藏")
        } else {
            let item = FavoriteItem(songId: song.id, name: song.name, size: song.size, addedAt: now)
            favorites.removeAll { $0.key == item.key }
            favoriteRemoved.removeAll { $0.key == item.key }
            favorites.append(item)
            showToast("已收藏")
        }
        saveFavoritesLocal()
        rebuildDisplay()
        markSyncDirtyAndSchedule()
        DiagLog.log("favorite", "toggle \(song.name) now=\(favorites.count) tombstones=\(favoriteRemoved.count)")
    }

    // MARK: - Delete / restore from library

    func deleteFromLibrary(_ song: Song) {
        guard !isDeleted(song) else { return }
        let ev = DeletedEvent(songId: song.id, name: song.name, size: song.size, deletedAt: nowMillis())
        deletedEvents.removeAll { $0.key == ev.key }
        deletedEvents.append(ev)
        saveDeletedLocal()

        let wasCurrent = currentSong?.id == song.id
        if wasCurrent { stopPlayback(clearCurrent: true) }

        removeCachedAudio(for: song)
        removeDownload(for: song, deleteFile: true)

        rebuildDisplay()
        markSyncDirtyAndSchedule()
        showToast("已从曲库删除，可在“已删除”里恢复")
        DiagLog.log("deleted", "delete \(song.name)")
        if wasCurrent { locateCurrentIfPossible() }
    }

    func restoreDeleted(key: String) {
        guard let idx = deletedEvents.firstIndex(where: { $0.key == key || $0.songId == key }) else { return }
        let prev = deletedEvents[idx]
        let ev = DeletedEvent(songId: prev.songId, name: prev.name, size: prev.size, restoredAt: nowMillis())
        deletedEvents.removeAll { $0.key == key }
        deletedEvents.append(ev)
        saveDeletedLocal()
        rebuildDisplay()
        markSyncDirtyAndSchedule()
        showToast("已恢复《\(SongName.displayTitle(Song(id: prev.songId ?? "", name: prev.name, size: prev.size), organize: settings.autoOrganize))》")
        DiagLog.log("deleted", "restore \(prev.name)")
    }

    // MARK: - Recent

    func recordRecent(_ song: Song) {
        recent.removeAll { $0.songId == song.id || ($0.name == song.name && $0.size == song.size) }
        recent.insert(RecentItem(songId: song.id, name: song.name, size: song.size, at: nowMillis()), at: 0)
        if recent.count > 200 { recent = Array(recent.prefix(200)) }
        saveRecent()
    }
}
