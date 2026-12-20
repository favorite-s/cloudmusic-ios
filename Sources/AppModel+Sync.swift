import Foundation

extension AppModel {

    /// 设置 → 云同步 → 「同步提示弹窗」总开关（持久化沿用 autoSyncToast，兼容旧设置）。
    /// 关闭后所有同步 Toast（进行中 / 排队 / 成功 / 失败）都不弹；同步、重试、lastError 状态仍照常。
    func showSyncToast(_ text: String, isError: Bool = false) {
        guard settings.autoSyncToast else { return }
        showToast(text, isError: isError)
    }

    // MARK: - Scheduling

    func needsForegroundSyncCheck(threshold: TimeInterval = 60) -> Bool {
        guard !isDemo, authState == .loggedIn, !accountKey.isEmpty else { return false }
        let last = persistedSync.lastSyncAt
        if last <= 0 { return true }
        return Double(nowMillis() - last) / 1000.0 >= threshold
    }

    func onAppBecameActive() {
        if !DemoSupport.isDemo, settings.debugServerEnabled,
           !DebugServer.shared.isRunning, !DebugServer.shared.isStarting {
            DebugServer.shared.start()
        }
        if isDemo { refreshCacheStats(); return }
        // 回到前台：用户在「文件」App 里往 Documents/本地音乐 放过音频时刷新本地音乐。
        if page == .localMusic { refreshLocalMusic(); rebuildDisplay() }
        guard authState == .loggedIn else { return }
        refreshCacheStats()
        if needsForegroundSyncCheck(threshold: 60) {
            scheduleSync(delay: 0.3)
        }
    }

    func startPeriodicSyncTimer() {
        guard periodicSyncTask == nil else { return }
        periodicSyncTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 120_000_000_000)
                } catch {
                    break
                }
                guard let self, !Task.isCancelled else { break }
                if self.authState == .loggedIn, !self.syncIsRunning,
                   self.needsForegroundSyncCheck(threshold: 110) {
                    self.scheduleSync(delay: 0.05)
                }
            }
        }
    }

    func markSyncDirtyAndSchedule() {
        guard !isDemo, authState == .loggedIn, !accountKey.isEmpty else { return }
        let now = nowMillis()
        persistedSync.dirty = true
        persistedSync.changedAt = now
        syncRetryCount = 0
        // 注意：当 syncNow 正在某个 debounce/retry Task 里运行时，绝不能 cancel 它——
        // 之前这里无条件 cancel 会把正在进行的网络请求打断成 URLError.cancelled（“已取消”），
        // 然后失败 Toast + 重试。运行中只标记 syncAgain，由 defer 统一再排下一轮。
        if !syncIsRunning { syncRetryTask?.cancel() }
        StoreIO.save(persistedSync, to: AppPaths.sync)
        scheduleSync(delay: 0.7)
    }

    func scheduleSync(delay: TimeInterval) {
        guard !isDemo, authState == .loggedIn, !accountKey.isEmpty else { return }
        if syncIsRunning {
            syncAgain = true
            return
        }
        syncDebounceTask?.cancel()
        syncRetryTask?.cancel()
        let nanos = UInt64(max(0.0, delay) * 1_000_000_000.0)
        syncDebounceTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: nanos)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            await self.syncNow(manual: false)
        }
    }

    private func scheduleSyncRetry() {
        guard authState == .loggedIn else { return }
        guard syncRetryCount < 3 else { return }
        let delays: [Double] = [15, 45, 120]
        let delay = delays[min(syncRetryCount, delays.count - 1)]
        syncRetryCount += 1
        syncRetryTask?.cancel()
        syncRetryTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000.0))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            await self.syncNow(manual: false)
        }
    }

    // MARK: - Manual entry

    func requestManualSync() {
        if syncIsRunning {
            syncAgain = true
            showSyncToast("正在同步，完成后会显示结果")
            return
        }
        syncRetryTask?.cancel()
        syncDebounceTask?.cancel()
        syncRetryCount = 0
        Task { await self.syncNow(manual: true) }
    }

    /// 取消不是失败：换页 / 新改动触发重排、App 退后台、URLSession 取消都可能抛 cancelled。
    /// 不能把它写进 lastError、弹“自动同步未生效：已取消”，也不能当普通失败疯狂重试。
    private func isSyncCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let u = error as? URLError, u.code == .cancelled { return true }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return true }
        let msg = error.localizedDescription
        return msg == "已取消" || msg.localizedCaseInsensitiveContains("cancelled")
    }

    // MARK: - Main sync (merge-first v2)

    func syncNow(manual: Bool) async {
        guard !isDemo else { return }
        guard authState == .loggedIn, !accountKey.isEmpty else {
            if manual { showSyncToast("请先登录天翼云盘", isError: true) }
            return
        }
        if syncIsRunning {
            syncAgain = true
            if manual { showSyncToast("正在同步，请稍候…") }
            return
        }
        if manual {
            syncRetryTask?.cancel()
            syncDebounceTask?.cancel()
            syncRetryCount = 0
        }

        syncIsRunning = true
        syncInProgress = true
        let gen = syncGeneration
        let accountAtStart = accountKey
        let startedChangedAt = persistedSync.changedAt
        let wasDirty = persistedSync.dirty
        var didUpload = false
        var finishedOK = false

        DiagLog.log("sync", "start manual=\(manual) local fav=\(favorites.count) rem=\(favoriteRemoved.count) lyr=\(chosenLyrics.count) off=\(lyricOffsets.count) del=\(deletedEvents.count)")

        defer {
            if gen == syncGeneration {
                syncIsRunning = false
                syncInProgress = false
                if syncAgain {
                    syncAgain = false
                    scheduleSync(delay: 0.3)
                }
            }
        }

        do {
            let files = try await CloudClient.shared.listRootFilesAll()
            if gen != syncGeneration || accountKey != accountAtStart { return }
            let candidates = files.filter { SyncLogic.isFavoritesFileName($0.name) }
            let latest = candidates.max { a, b in
                if a.lastOpTime != b.lastOpTime { return a.lastOpTime < b.lastOpTime }
                return a.id < b.id
            }
            let legacy = latest.map { SyncLogic.isLegacyFileName($0.name) } ?? false

            var remote = SharedSyncFile()
            let hasRemote: Bool
            if let latest {
                hasRemote = true
                let data = try await CloudClient.shared.downloadFileData(fileId: latest.id)
                if gen != syncGeneration || accountKey != accountAtStart { return }
                do {
                    remote = try JSONDecoder().decode(SharedSyncFile.self, from: data)
                } catch {
                    throw SyncError.invalidFile("云端名单解析失败：\(error.localizedDescription)")
                }
                DiagLog.log("sync", "remote file=\(latest.name) fav=\(remote.favorites.count) lyr=\(remote.lyrics.count) off=\(remote.lyricOffsets.count) del=\(remote.deleted.count)")
            } else {
                hasRemote = false
            }

            // 下载/解析期间本机又发生改动：本轮放弃，稍后重来（避免用旧合并结果覆盖新改动）。
            if persistedSync.changedAt != startedChangedAt {
                DiagLog.log("sync", "local changed during fetch, retry later")
                finishedOK = true
                syncAgain = true
                return
            }
            if wasDirty && persistedSync.changedAt != startedChangedAt { return }

            let localState = SyncLocalState(favorites: favorites,
                                            favoriteRemoved: favoriteRemoved,
                                            lyrics: Array(chosenLyrics.values),
                                            offsets: Array(lyricOffsets.values),
                                            deleted: deletedEvents,
                                            dirty: persistedSync.dirty)
            let result = SyncLogic.merge(local: localState, remote: remote, hasRemote: hasRemote, legacy: legacy)

            // 应用合并结果（远端较新的歌词/偏移/删除也会落回本机）。
            favorites = result.favorites
            favoriteRemoved = result.favoriteRemoved
            deletedEvents = result.deleted
            chosenLyrics = Dictionary(uniqueKeysWithValues: result.lyrics.map { ($0.id, $0) })
            lyricOffsets = Dictionary(uniqueKeysWithValues: result.offsets.map { ($0.id, $0) })
            saveFavoritesLocal()
            saveDeletedLocal()
            persistChosenLyrics()
            persistOffsets()
            // 性能：每 2 分钟的自动同步即使没变化也会走这里；旧实现无条件 rebuildDisplay()，
            // 白白重建 671 首的 plan / 收藏排序。只有显示相关数据变了才重建列表；
            // 仅歌词 / 偏移变化时只重读当前歌词；全无变化则什么也不做。
            let displayChanged = result.favoritesChanged || result.removedChanged || result.deletedChanged
            if displayChanged { rebuildDisplay() }
            if let cur = currentSong, isDeleted(cur) {
                stopPlayback(clearCurrent: true)
                showToast("当前歌曲已从其他设备删除")
            } else if result.lyricsChanged || result.offsetsChanged {
                reloadCurrentLyricsFromStore()
            }

            if result.needsUpload {
                let snapshotChangedAt = persistedSync.changedAt
                persistedSync.dirty = true
                StoreIO.save(persistedSync, to: AppPaths.sync)

                let uploadState = SyncLocalState(favorites: favorites,
                                                 favoriteRemoved: favoriteRemoved,
                                                 lyrics: Array(chosenLyrics.values),
                                                 offsets: Array(lyricOffsets.values),
                                                 deleted: deletedEvents,
                                                 dirty: true)
                let uploadFile = SyncLogic.makeSharedFile(state: uploadState)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(uploadFile)
                let name = SyncLogic.fileName()
                try await CloudClient.shared.uploadRootFile(name: name, data: data)
                if gen != syncGeneration || accountKey != accountAtStart { return }

                // 以“云盘里确实出现新名单”为成功判据。
                let after = try await CloudClient.shared.listRootFilesAll()
                guard after.contains(where: { $0.name == name }) else {
                    throw CloudError.upload("上传后未在云盘根目录发现新名单")
                }
                didUpload = true
                for old in candidates where old.name != name {
                    let ok = await CloudClient.shared.deleteRootFile(id: old.id)
                    DiagLog.log("sync", "delete old \(old.name) ok=\(ok)")
                }
                persistedSync.lastFile = name
                persistedSync.lastError = ""
                persistedSync.syncedOnce = true
                persistedSync.lastSyncAt = nowMillis()
                if persistedSync.changedAt == snapshotChangedAt {
                    persistedSync.dirty = false
                } else {
                    persistedSync.dirty = true
                    syncAgain = true
                }
                StoreIO.save(persistedSync, to: AppPaths.sync)
                DiagLog.log("sync", "upload ok name=\(name) fav=\(favorites.count) lyr=\(chosenLyrics.count) off=\(lyricOffsets.count) del=\(deletedEvents.count)")
            } else {
                // 不上传：只清理比 latest 旧的其他名单。
                if let latest {
                    for old in candidates where old.id != latest.id {
                        let ok = await CloudClient.shared.deleteRootFile(id: old.id)
                        DiagLog.log("sync", "delete stale \(old.name) ok=\(ok)")
                    }
                    persistedSync.lastFile = latest.name
                }
                persistedSync.lastError = ""
                persistedSync.syncedOnce = true
                persistedSync.lastSyncAt = nowMillis()
                if persistedSync.changedAt == startedChangedAt {
                    persistedSync.dirty = false
                }
                StoreIO.save(persistedSync, to: AppPaths.sync)
                DiagLog.log("sync", "no upload needed fav=\(favorites.count) lyr=\(chosenLyrics.count) off=\(lyricOffsets.count)")
            }
            finishedOK = true
            syncRetryCount = 0

            if manual {
                let fname = persistedSync.lastFile
                let extra = fname.isEmpty ? "" : " · \(fname)"
                showSyncToast("云端同步完成：\(favorites.count) 条收藏 · \(chosenLyrics.count) 条歌词\(extra)")
            } else if didUpload {
                showSyncToast("收藏已同步到云盘（\(favorites.count) 条）")
            }
        } catch {
            if gen != syncGeneration || accountKey != accountAtStart { return }
            if isSyncCancellation(error) {
                // 设备层 / 账号层都可能有新改动：不在本地失败，清静地按退避重试（不弹错误 Toast）。
                DiagLog.log("sync", "cancelled (ignored, not a failure)")
                if !manual, persistedSync.dirty || persistedSync.changedAt != startedChangedAt {
                    scheduleSyncRetry()
                }
                return
            }
            let message = error.localizedDescription
            persistedSync.lastError = message
            persistedSync.lastSyncAt = nowMillis()
            StoreIO.save(persistedSync, to: AppPaths.sync)
            DiagLog.log("sync", "fail: \(message)")
            if manual {
                showSyncToast("云端同步未完成：\(message)", isError: true)
            } else {
                showSyncToast("自动同步未生效：\(message)", isError: true)
                scheduleSyncRetry()
            }
            finishedOK = false
        }

        if !finishedOK && manual {
            // 手动失败时也给出明确反馈；自动失败走重试。
        }
    }
}
