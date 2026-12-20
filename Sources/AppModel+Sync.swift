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
        appIsActive = true
        if !DemoSupport.isDemo, settings.debugServerEnabled,
           !DebugServer.shared.isRunning, !DebugServer.shared.isStarting {
            DebugServer.shared.start()
        }
        if isDemo { refreshCacheStats(); return }
        // 回到前台：用户在「文件」App 里往 Documents/本地音乐 放过音频时刷新本地音乐。
        if page == .localMusic { refreshLocalMusic(); rebuildDisplay() }
        guard authState == .loggedIn else { return }
        refreshCacheStats()
        // B：回到前台立即轻量刷新 /云盘音乐，并恢复 20s 定时器。
        onAppBecameActiveCloudRefresh()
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

    /// 云盘根目录里当前最新的共享名单 + 所有候选名单（按 lastOpTime / id 选 latest）。
    private func latestSyncCandidate(_ files: [CloudFile]) -> (latest: CloudFile?, candidates: [CloudFile]) {
        let candidates = files.filter { SyncLogic.isFavoritesFileName($0.name) }
        let latest = candidates.max { a, b in
            if a.lastOpTime != b.lastOpTime { return a.lastOpTime < b.lastOpTime }
            return a.id < b.id
        }
        return (latest, candidates)
    }

    /// 应用合并结果到本机；只做真正需要的刷新：
    /// - 收藏 / 墓碑 / 删除变化 → rebuildDisplay；
    /// - 当前歌被远端删除 → 停止；
    /// - 仅歌词 / 偏移变化 → 立刻 reloadCurrentLyricsFromStore（当前播放页 / 底栏 / 锁屏歌词 / offset 立即刷新）。
    private func applyMergedSyncResult(_ result: SyncMergeResult) {
        favorites = result.favorites
        favoriteRemoved = result.favoriteRemoved
        deletedEvents = result.deleted
        // 2.3.7：账号共享歌词/偏移里即使还有设备歌曲（旧版本镜像 / 其它端旧数据）也不落进账号层；
        // 设备歌曲只在 deviceLyrics 里保存。收藏不在此过滤（收藏仍跟账号）。
        let deviceIDs = deviceOwnedLyricIDs()
        chosenLyrics = Dictionary(uniqueKeysWithValues: result.lyrics.filter { !deviceIDs.contains($0.id) }
            .map { ($0.id, $0) })
        lyricOffsets = Dictionary(uniqueKeysWithValues: result.offsets.filter { !deviceIDs.contains($0.id) }
            .map { ($0.id, $0) })
        saveFavoritesLocal()
        saveDeletedLocal()
        persistChosenLyrics()
        persistOffsets()
        let displayChanged = result.favoritesChanged || result.removedChanged || result.deletedChanged
        if displayChanged { rebuildDisplay() }
        if let cur = currentSong, isDeleted(cur) {
            stopPlayback(clearCurrent: true)
            showToast("当前歌曲已从其他设备删除")
        } else if result.lyricsChanged || result.offsetsChanged {
            reloadCurrentLyricsFromStore()
        }
    }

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
                // B：收藏同步完成后轻量刷新 /云盘音乐（不新增共享字段）。
                if finishedOK { scheduleCloudFolderRefresh(reason: "sync") }
            }
        }

        do {
            let files = try await CloudClient.shared.listRootFilesAll()
            if gen != syncGeneration || accountKey != accountAtStart { return }
            let initialSelection = latestSyncCandidate(files)
            var candidates = initialSelection.candidates
            var latest = initialSelection.latest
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

            // 2.3.7：账号→设备层「只补空」迁移（旧版本下载的歌曲若设备层还空，先保住账号已有词/偏移），
            // 再做设备行过滤；之后的远端合并不会覆盖设备层。
            migrateAllDownloadedLyricsToDeviceIfNeeded()
            let localState = SyncLocalState(favorites: favorites,
                                            favoriteRemoved: favoriteRemoved,
                                            lyrics: accountSyncLyrics(),
                                            offsets: accountSyncOffsets(),
                                            deleted: deletedEvents,
                                            dirty: persistedSync.dirty)
            var result = SyncLogic.merge(local: localState, remote: remote, hasRemote: hasRemote, legacy: legacy)

            // 应用合并结果（远端较新的歌词/偏移/删除落回本机；性能：只按需刷新）。
            applyMergedSyncResult(result)

            if result.needsUpload {
                // 上传前重新读最新（与 PC #uploadItems 对拍、不改 schema）：
                // 首轮 list/download 到真正上传之间可能有其它设备写了新名单；直接用第一次读到的
                // 旧 remote extras 上传会覆盖别人新改的歌词 / 偏移 / 收藏。这里重新列云盘、下载最新、
                // 按 id 再合并本机 + 最新远端；latest 又变化就继续重试（最多 3 轮），稳定后才上传。
                var mergedLatest: CloudFile? = latest
                var attempts = 0
                while result.needsUpload && attempts < 3 {
                    attempts += 1
                    let freshFiles = try await CloudClient.shared.listRootFilesAll()
                    if gen != syncGeneration || accountKey != accountAtStart { return }
                    let selection = latestSyncCandidate(freshFiles)
                    candidates = selection.candidates
                    latest = selection.latest
                    let freshLatest = selection.latest
                    let unchanged = freshLatest?.id == mergedLatest?.id
                        && freshLatest?.name == mergedLatest?.name
                    if unchanged { break }

                    var freshRemote = SharedSyncFile()
                    var freshHasRemote = false
                    var freshLegacy = false
                    if let fl = freshLatest {
                        freshHasRemote = true
                        freshLegacy = SyncLogic.isLegacyFileName(fl.name)
                        let data = try await CloudClient.shared.downloadFileData(fileId: fl.id)
                        if gen != syncGeneration || accountKey != accountAtStart { return }
                        do {
                            freshRemote = try JSONDecoder().decode(SharedSyncFile.self, from: data)
                        } catch {
                            throw SyncError.invalidFile("云端名单解析失败：\(error.localizedDescription)")
                        }
                        DiagLog.log("sync", "pre-upload re-read \(fl.name) fav=\(freshRemote.favorites.count) lyr=\(freshRemote.lyrics.count) off=\(freshRemote.lyricOffsets.count) del=\(freshRemote.deleted.count)")
                    }
                    let latestLocalState = SyncLocalState(favorites: favorites,
                                                          favoriteRemoved: favoriteRemoved,
                                                          lyrics: accountSyncLyrics(),
                                                          offsets: accountSyncOffsets(),
                                                          deleted: deletedEvents,
                                                          dirty: persistedSync.dirty)
                    let remerged = SyncLogic.merge(local: latestLocalState, remote: freshRemote,
                                                   hasRemote: freshHasRemote, legacy: freshLegacy)
                    applyMergedSyncResult(remerged)
                    result = remerged
                    mergedLatest = freshLatest
                }
            }

            if result.needsUpload {
                let snapshotChangedAt = persistedSync.changedAt
                persistedSync.dirty = true
                StoreIO.save(persistedSync, to: AppPaths.sync)

                let uploadState = SyncLocalState(favorites: favorites,
                                                 favoriteRemoved: favoriteRemoved,
                                                 lyrics: accountSyncLyrics(),
                                                 offsets: accountSyncOffsets(),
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
                } else {
                    // 首轮 merge 之后 / 上传前重读期间本机又改了：保持 dirty 并排下一轮，别丢改动。
                    persistedSync.dirty = true
                    syncAgain = true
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
