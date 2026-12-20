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
        DiagLog.log("life", "active")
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
            DiagLog.log("sync", "foreground trigger lastSyncAt=\(persistedSync.lastSyncAt)")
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
                if self.authState == .loggedIn, self.appIsActive, !self.syncIsRunning,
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
        // 2.3.8：本地改动后 0.4s 开跑（先合并短时间多次触发；不再白等 0.7s）。
        scheduleSync(delay: 0.4)
    }

    func scheduleSync(delay: TimeInterval) {
        guard !isDemo, authState == .loggedIn, !accountKey.isEmpty else { return }
        if syncIsRunning {
            // 2.3.8：只有 sync 进行期间本地账号数据真的变了才排下一轮；
            // 回前台 / 定时 / 关播放页等“新鲜度检查”不再把一轮正在跑的 sync 变成连续两轮。
            if persistedSync.changedAt > syncStartedChangedAt { syncAgain = true }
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
        let applyStarted = Date()
        let oldFavorites = favorites
        let oldRemoved = favoriteRemoved
        let oldDeleted = deletedEvents
        let oldChosen = chosenLyrics
        let oldOffsets = lyricOffsets
        if result.favorites != favorites { favorites = result.favorites }
        if result.favoriteRemoved != favoriteRemoved { favoriteRemoved = result.favoriteRemoved }
        if result.deleted != deletedEvents { deletedEvents = result.deleted }
        // 2.3.7：账号共享歌词/偏移里即使还有设备歌曲（旧版本镜像 / 其它端旧数据）也不落进账号层；
        // 设备歌曲只在 deviceLyrics 里保存。收藏不在此过滤（收藏仍跟账号）。
        let deviceIDs = deviceOwnedLyricIDs()
        let newChosen = Dictionary(uniqueKeysWithValues: result.lyrics.filter { !deviceIDs.contains($0.id) }
            .map { ($0.id, $0) })
        let newOffsets = Dictionary(uniqueKeysWithValues: result.offsets.filter { !deviceIDs.contains($0.id) }
            .map { ($0.id, $0) })
        let chosenChanged = newChosen != oldChosen
        let offsetsChanged = newOffsets != oldOffsets
        if chosenChanged { chosenLyrics = newChosen; persistChosenLyrics() }
        if offsetsChanged { lyricOffsets = newOffsets; persistOffsets() }
        // 2.3.8：文件没变化就跳过重写（以前每次 sync 都写 favorites / deleted / chosen / offsets 四个文件）。
        let favChanged = favorites != oldFavorites || favoriteRemoved != oldRemoved
        let deletedChanged = deletedEvents != oldDeleted
        if favChanged { saveFavoritesLocal() }
        if deletedChanged { saveDeletedLocal() }
        let displayChanged = favorites != oldFavorites || favoriteRemoved != oldRemoved || deletedEvents != oldDeleted
        if displayChanged { rebuildDisplay() }
        if let cur = currentSong, isDeleted(cur) {
            stopPlayback(clearCurrent: true)
            showToast("当前歌曲已从其他设备删除")
        } else if chosenChanged || offsetsChanged {
            reloadCurrentLyricsFromStore()
        }
        let applyMs = Int(Date().timeIntervalSince(applyStarted) * 1000)
        if favChanged || deletedChanged || chosenChanged || offsetsChanged || applyMs >= 20 {
            DiagLog.log("sync", "apply fav=\(favChanged) del=\(deletedChanged) lyr=\(chosenChanged) off=\(offsetsChanged) took=\(applyMs)ms")
        }
    }

    func syncNow(manual: Bool) async {
        guard !isDemo else { return }
        guard authState == .loggedIn, !accountKey.isEmpty else {
            if manual { showSyncToast("请先登录天翼云盘", isError: true) }
            return
        }
        if syncIsRunning {
            if persistedSync.changedAt > syncStartedChangedAt { syncAgain = true }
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
        syncStartedChangedAt = startedChangedAt
        let wasDirty = persistedSync.dirty
        var didUpload = false
        var finishedOK = false
        let syncStartedAt = Date()
        func elapsedMs() -> Int { Int(Date().timeIntervalSince(syncStartedAt) * 1000) }

        DiagLog.log("sync", "start manual=\(manual) local fav=\(favorites.count) rem=\(favoriteRemoved.count) lyr=\(chosenLyrics.count) off=\(lyricOffsets.count) del=\(deletedEvents.count)")

        defer {
            if gen == syncGeneration {
                syncLastTookMs = elapsedMs()
                syncLastTrigger = manual ? "manual" : "auto"
                syncIsRunning = false
                syncInProgress = false
                if syncAgain {
                    syncAgain = false
                    scheduleSync(delay: 0.3)
                }
                // 2.3.8：sync 完成后不再立即触发 B 目录刷新（同步并不新增歌曲；B 由回前台/进首页/20s 定时器负责），
                // 避免刚同步完又拉 12 页 /云盘音乐 抢网络。
            }
        }

        do {
            let listStartedAt = Date()
            let files = try await CloudClient.shared.listRootFilesAll()
            if gen != syncGeneration || accountKey != accountAtStart { return }
            let listMs = Int(Date().timeIntervalSince(listStartedAt) * 1000)
            let initialSelection = latestSyncCandidate(files)
            var candidates = initialSelection.candidates
            var latest = initialSelection.latest
            var mergedLatest: CloudFile? = latest
            var result = SyncMergeResult()
            var skippedUpToDate = false
            let sameAsLast = latest != nil && latest?.name == persistedSync.lastFile
                && persistedSync.syncedOnce && persistedSync.lastError.isEmpty
            let dirtyNow = persistedSync.dirty || persistedSync.changedAt != startedChangedAt

            if sameAsLast, !dirtyNow {
                // 2.3.8：远端名单（按文件名）没变、本地也没改动 → 不再下载/解析/合并/写库；
                // 只做一次根目录 list 就结束（回前台/每 2 分钟/手动“立即同步”都走这里）。
                skippedUpToDate = true
                result.needsUpload = false
                DiagLog.log("sync", "up-to-date skip file=\(latest?.name ?? "") list=\(listMs)ms")
            } else if sameAsLast, dirtyNow {
                // 远端没变、只有本地改动：不需要下载/合并，直接进入 pre-upload re-read → 上传。
                result.needsUpload = true
                DiagLog.log("sync", "local dirty, remote unchanged -> skip download list=\(listMs)ms")
            } else {
                let legacy = latest.map { SyncLogic.isLegacyFileName($0.name) } ?? false
                var remote = SharedSyncFile()
                let hasRemote = latest != nil
                if let latest {
                    let dlStartedAt = Date()
                    let data = try await CloudClient.shared.downloadFileData(fileId: latest.id)
                    if gen != syncGeneration || accountKey != accountAtStart { return }
                    do {
                        remote = try JSONDecoder().decode(SharedSyncFile.self, from: data)
                    } catch {
                        throw SyncError.invalidFile("云端名单解析失败：\(error.localizedDescription)")
                    }
                    let dlMs = Int(Date().timeIntervalSince(dlStartedAt) * 1000)
                    DiagLog.log("sync", "remote file=\(latest.name) fav=\(remote.favorites.count) lyr=\(remote.lyrics.count) off=\(remote.lyricOffsets.count) del=\(remote.deleted.count) list=\(listMs)ms download=\(dlMs)ms")
                }

                // 下载/解析期间本机又发生改动：本轮放弃，稍后重来（避免用旧合并结果覆盖新改动）。
                if persistedSync.changedAt != startedChangedAt {
                    DiagLog.log("sync", "local changed during fetch, retry later took=\(elapsedMs())ms")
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
                let mergeStartedAt = Date()
                result = SyncLogic.merge(local: localState, remote: remote, hasRemote: hasRemote, legacy: legacy)
                let mergeMs = Int(Date().timeIntervalSince(mergeStartedAt) * 1000)
                let applyStartedAt = Date()
                applyMergedSyncResult(result)
                let applyMs = Int(Date().timeIntervalSince(applyStartedAt) * 1000)
                DiagLog.log("sync", "merge=\(mergeMs)ms apply=\(applyMs)ms needsUpload=\(result.needsUpload)")
            }

            if result.needsUpload {
                // 上传前重新读最新（与 PC #uploadItems 对拍、不改 schema）：
                // 首轮 list/download 到真正上传之间可能有其它设备写了新名单；直接用第一次读到的
                // 旧 remote extras 上传会覆盖别人新改的歌词 / 偏移 / 收藏。这里重新列云盘、下载最新、
                // 按 id 再合并本机 + 最新远端；latest 又变化就继续重试（最多 3 轮），稳定后才上传。
                var attempts = 0
                while result.needsUpload && attempts < 3 {
                    attempts += 1
                    let preListStarted = Date()
                    let freshFiles = try await CloudClient.shared.listRootFilesAll()
                    if gen != syncGeneration || accountKey != accountAtStart { return }
                    let preListMs = Int(Date().timeIntervalSince(preListStarted) * 1000)
                    let selection = latestSyncCandidate(freshFiles)
                    candidates = selection.candidates
                    latest = selection.latest
                    let freshLatest = selection.latest
                    let unchanged = freshLatest?.id == mergedLatest?.id
                        && freshLatest?.name == mergedLatest?.name
                    if unchanged {
                        DiagLog.log("sync", "pre-upload list unchanged list=\(preListMs)ms attempts=\(attempts)")
                        break
                    }

                    var freshRemote = SharedSyncFile()
                    var freshHasRemote = false
                    var freshLegacy = false
                    if let fl = freshLatest {
                        freshHasRemote = true
                        freshLegacy = SyncLogic.isLegacyFileName(fl.name)
                        let freshDlStarted = Date()
                        let data = try await CloudClient.shared.downloadFileData(fileId: fl.id)
                        if gen != syncGeneration || accountKey != accountAtStart { return }
                        do {
                            freshRemote = try JSONDecoder().decode(SharedSyncFile.self, from: data)
                        } catch {
                            throw SyncError.invalidFile("云端名单解析失败：\(error.localizedDescription)")
                        }
                        DiagLog.log("sync", "pre-upload re-read \(fl.name) fav=\(freshRemote.favorites.count) lyr=\(freshRemote.lyrics.count) off=\(freshRemote.lyricOffsets.count) del=\(freshRemote.deleted.count) downloaded=\(Int(Date().timeIntervalSince(freshDlStarted) * 1000))ms")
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

            if skippedUpToDate {
                if let latest { persistedSync.lastFile = latest.name }
                persistedSync.lastError = ""
                persistedSync.syncedOnce = true
                persistedSync.lastSyncAt = nowMillis()
                if persistedSync.changedAt == startedChangedAt {
                    persistedSync.dirty = false
                } else {
                    persistedSync.dirty = true
                    syncAgain = true
                }
                StoreIO.save(persistedSync, to: AppPaths.sync)
                DiagLog.log("sync", "no upload needed (up-to-date) fav=\(favorites.count) lyr=\(chosenLyrics.count) off=\(lyricOffsets.count) took=\(elapsedMs())ms")
            } else if result.needsUpload {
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
                let uploadStartedAt = Date()
                try await CloudClient.shared.uploadRootFile(name: name, data: data)
                if gen != syncGeneration || accountKey != accountAtStart { return }
                let uploadMs = Int(Date().timeIntervalSince(uploadStartedAt) * 1000)

                // 以“云盘里确实出现新名单”为成功判据。
                // 2.3.8：after-list 与删除旧名单并发（之前是先等 after-list，再逐个串行 delete）。
                let oldCandidates = candidates.filter { $0.name != name }
                let afterStartedAt = Date()
                async let afterTask = CloudClient.shared.listRootFilesAll()
                let deleted = await withTaskGroup(of: (String, Bool).self) { group in
                    for old in oldCandidates {
                        group.addTask { (old.name, await CloudClient.shared.deleteRootFile(id: old.id)) }
                    }
                    var out: [(String, Bool)] = []
                    for await pair in group { out.append(pair) }
                    return out
                }
                let after = try await afterTask
                let afterMs = Int(Date().timeIntervalSince(afterStartedAt) * 1000)
                guard after.contains(where: { $0.name == name }) else {
                    throw CloudError.upload("上传后未在云盘根目录发现新名单")
                }
                didUpload = true
                for (oldName, ok) in deleted { DiagLog.log("sync", "delete old \(oldName) ok=\(ok)") }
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
                DiagLog.log("sync", "upload ok name=\(name) fav=\(favorites.count) lyr=\(chosenLyrics.count) off=\(lyricOffsets.count) del=\(deletedEvents.count) upload=\(uploadMs)ms afterDelete=\(afterMs)ms took=\(elapsedMs())ms")
            } else {
                // 不上传：只清理比 latest 旧的其他名单。
                if let latest {
                    let stale = candidates.filter { $0.id != latest.id }
                    if !stale.isEmpty {
                        let deleted = await withTaskGroup(of: (String, Bool).self) { group in
                            for old in stale {
                                group.addTask { (old.name, await CloudClient.shared.deleteRootFile(id: old.id)) }
                            }
                            var out: [(String, Bool)] = []
                            for await pair in group { out.append(pair) }
                            return out
                        }
                        for (oldName, ok) in deleted { DiagLog.log("sync", "delete stale \(oldName) ok=\(ok)") }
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
                DiagLog.log("sync", "no upload needed fav=\(favorites.count) lyr=\(chosenLyrics.count) off=\(lyricOffsets.count) took=\(elapsedMs())ms")
            }
            finishedOK = true
            syncRetryCount = 0

            if manual {
                let fname = persistedSync.lastFile
                let extra = fname.isEmpty ? "" : " · \(fname)"
                showSyncToast("云端同步完成：\(favorites.count) 条收藏 · \(chosenLyrics.count) 条歌词\(extra)\(skippedUpToDate ? " · 已是最新" : "")")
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
            DiagLog.log("sync", "fail: \(message) took=\(elapsedMs())ms")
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
