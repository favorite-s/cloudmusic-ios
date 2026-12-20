import Foundation

// MARK: - B: cloud file tree canonical → lightweight `/云盘音乐` folder refresh
//
// 三端定稿（PC + Android 确认）：
// - **不新增 uploads 字段 / 不改共享 schema**；云端文件树 canonical。
// - 前台 onResume / 打开云盘音乐 / 收藏同步完成后 / 前台每 20s，轻量 list `/云盘音乐` 目录（不全盘扫描），
//   按 fileId 合并新文件进账号 library、更新 name/size；新增 >0 提示「云盘音乐新增 N 首」。
// - 仅当本地扫描根 == `/云盘音乐` 才收敛删除；iOS 的扫描根是云盘根 `/`（-11），所以**只增改、不删**。
// - 失败只写 DiagLog，不弹 toast；防重入；离开前台停。
// - 本轮 iOS 没有上传云盘，上传前查重留待以后有上传时再做。

extension AppModel {
    static let cloudRefreshFolderName = "云盘音乐"

    /// 前台定时器：每 20s 轻量刷新（15–30s 区间）；离开前台 cancel。
    func startCloudFolderRefreshTimer() {
        guard cloudFolderRefreshTimerTask == nil else { return }
        cloudFolderRefreshTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 20_000_000_000) } catch { break }
                guard let self, !Task.isCancelled else { break }
                guard self.appIsActive, self.authState == .loggedIn, !self.isDemo,
                      !self.accountKey.isEmpty, !self.isScanning,
                      !self.syncIsRunning, !self.persistedSync.dirty else { continue }
                await self.refreshCloudFolderLight(reason: "timer")
            }
        }
    }

    /// 离开前台：停定时器 + 取消待执行的 debounce；进行中的刷新回来后会因 appIsActive=false 丢弃结果。
    func onAppEnteredBackground() {
        appIsActive = false
        DiagLog.log("life", "background")
        cloudFolderRefreshTimerTask?.cancel()
        cloudFolderRefreshTimerTask = nil
        cloudFolderRefreshTask?.cancel()
        cloudFolderRefreshTask = nil
    }

    /// 回到前台：恢复 appIsActive、启动 20s 定时器，并立即做一次轻量刷新。
    func onAppBecameActiveCloudRefresh() {
        appIsActive = true
        startCloudFolderRefreshTimer()
        scheduleCloudFolderRefresh(reason: "active", force: true)
    }

    /// debounce 0.3s + 5s 节流 + 防重入；失败静默（只日志）。
    func scheduleCloudFolderRefresh(reason: String, force: Bool = false) {
        guard appIsActive, authState == .loggedIn, !isDemo, !accountKey.isEmpty, !isScanning else { return }
        // 2.3.8：同步进行中先不跑 B（list /云盘音乐 12 页很吃网络）；同步结束后的 20s 定时器会补上。
        guard !syncIsRunning, !syncInProgress, !persistedSync.dirty,
              !needsForegroundSyncCheck(threshold: 60) else { return }
        // 只在云盘音乐首页可见时做：设置页 / 播放页 / 抽屉打开时不做，回列表时再触发（避免与设置滚动 / 播放抢主线程）。
        guard page == .library, !isPlayerPresented else { return }
        if cloudFolderRefreshRunning { return }
        let now = Date().timeIntervalSince1970
        if !force, now - cloudFolderRefreshLastAt < 10 { return }
        cloudFolderRefreshTask?.cancel()
        cloudFolderRefreshTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: 300_000_000) } catch { return }
            guard let self, !Task.isCancelled else { return }
            await self.refreshCloudFolderLight(reason: reason)
        }
    }

    /// 轻量 list `/云盘音乐`（只该目录，不递归）→ 按 fileId 合并 → 落盘 + rebuild + 新增提示。
    /// 不删除（扫描根 `/` != `/云盘音乐`）；不新增任何共享字段；失败只 DiagLog。
    func refreshCloudFolderLight(reason: String) async {
        guard appIsActive, authState == .loggedIn, !isDemo, !accountKey.isEmpty, !isScanning else { return }
        if reason != "debug" {
            guard !syncIsRunning, !syncInProgress, !persistedSync.dirty else { return }
        }
        guard scanBackupSongs == nil else { return }
        if reason != "debug" {
            // 设置 / 播放页 / 抽屉不刷新；debug 手动触发例外。
            guard page == .library, !isPlayerPresented else { return }
        }
        guard !cloudFolderRefreshRunning else { return }
        cloudFolderRefreshRunning = true
        let keyAtStart = accountKey
        let gen = scanGeneration
        cloudFolderRefreshLastAt = Date().timeIntervalSince1970
        cloudFolderRefreshLastReason = reason
        defer { cloudFolderRefreshRunning = false }

        do {
            let cookie = SessionStore.shared.cookieHeader()
            var folderId: String
            if cloudRefreshFolderAccount == keyAtStart, let cached = cloudRefreshFolderId {
                folderId = cached
            } else {
                guard let folder = try await CloudClient.lightFindRootFolder(named: Self.cloudRefreshFolderName, cookie: cookie) else {
                    DiagLog.log("cloudRefresh", "skip reason=\(reason): no /\(Self.cloudRefreshFolderName) folder")
                    return
                }
                if cloudRefreshFolderAccount == keyAtStart {
                    cloudRefreshFolderId = folder.id
                    cloudRefreshFolderAccount = keyAtStart
                }
                folderId = folder.id
            }
            // 非隔离静态方法：URL / JSON 解码在后台执行，不占主线程（1135 个文件约 12 页）。
            let files = try await CloudClient.lightListFolderAllFiles(folderId: folderId, cookie: cookie)
            // 期间扫描 / 换号 / 退后台 / 登录失效：丢弃结果（不能覆盖扫描结果）。
            guard appIsActive, authState == .loggedIn, accountKey == keyAtStart,
                  gen == scanGeneration, !isScanning else { return }
            let plan = CloudFolderRefreshLogic.merge(songs: songs, files: files.map {
                CloudRefreshFile(id: $0.id, name: $0.name, size: $0.size)
            })
            cloudFolderRefreshLastFiles = files.count
            cloudFolderRefreshLastAdded = plan.added
            cloudFolderRefreshLastUpdated = plan.updated
            guard plan.added > 0 || plan.updated > 0 else { return }
            songs = plan.songs
            StoreIO.save(songs, to: AppPaths.libraryFile(keyAtStart))
            rebuildDisplay()
            locateCurrentIfPossible()
            DiagLog.log("cloudRefresh", "reason=\(reason) files=\(files.count) added=\(plan.added) updated=\(plan.updated) total=\(songs.count)")
            if plan.added > 0 {
                // 只新增才提示；更新名称/大小不刷屏。
                showToast("云盘音乐新增 \(plan.added) 首")
            }
            } catch {
            // 失败只日志，不弹 toast、不触发登出（这是轻量刷新，不影响已有曲库）。
            DiagLog.log("cloudRefresh", "fail reason=\(reason): \(error.localizedDescription)")
            if cloudRefreshFolderAccount == keyAtStart {
                cloudRefreshFolderId = nil
                cloudRefreshFolderAccount = nil
            }
        }
    }
}
