# iOS 2.3.0 · B：上传后跨端互见（轻量刷新 `/云盘音乐`，不新增共享字段）

> 状态：测试分支 `lx-sources`（commit `4d531ce` 起）；**未 tag、未 push main、未发布**；A 云盘整理文件夹未做（等 Android 最终规则）。
> PC + Android 定稿口径：**B 不新增 uploads / 不改共享 schema**；云端文件树 canonical + 前台轻量 list `/云盘音乐`。

## 1. 口径与 iOS 实况

- **不新增任何共享字段 / 不改同步 schema**；收藏同步 / per-song 等既有协议不动。
- iOS 本地扫描根是 **云盘根 `/`（`-11`）**，不是 `/云盘音乐` → 按定稿 **只新增 / 更新、不收敛删除**（`scanRoot == /云盘音乐` 才删，iOS 不满足）。
- iOS 本轮没有上传云盘 → 上传前查重复用（同 fileId / 同名+同大小）本轮不做（等有上传时再做）；本轮做目录轻量刷新 + 合并 + 提示。
- A 云盘整理文件夹（MOVE 收拢到 `/云盘音乐`、保 fileId、同名规则…）**未实现**，等 Android 最终规则 / PC 统一后再按同规则做；不写共享、无墓碑、无锁。

## 2. 实现（`Sources/AppModel+CloudRefresh.swift` + `Sources/Logic/CloudFolderRefreshLogic.swift` + `CloudClient`）

### 2.1 轻量 list（只该目录，不全盘扫描）
- `CloudClient.findRootFolder(named: "云盘音乐")`：分页 list 根目录 `-11`（最多 20 页 / 60 条）只找名为 `云盘音乐` 的文件夹。
- `CloudClient.listFolderAllFiles(folderId:)`：只列该 folder（pageSize 100，≤50 页）；不递归、不扫整棵云盘树。
- 找不到该文件夹：只 `DiagLog.log("cloudRefresh", "skip reason=…: no /云盘音乐 folder")`，不提示。

### 2.2 合并（纯函数，可单测）
- `CloudFolderRefreshLogic.merge(songs:files:)`：
  - 支持音频后缀且 `1B < size ≤ 150MB`（**不套用全盘扫描的 2MB 下限**：320k m4a 的 LX 上传可能 <2MB；>150MB / 非音频忽略）；
  - 同 fileId：更新 name / size（变了才计 updated）；
  - 新 fileId：追加到 `songs` 末尾（计 added）；同批重复 fileId 只加一次；
  - **目录里没出现的老歌保留**（不删除）。
- 结果 `added > 0 || updated > 0` 才：`songs = plan.songs` → `StoreIO.save(songs, to: AppPaths.libraryFile(accountKey))` → `rebuildDisplay()` → `locateCurrentIfPossible()`。
- `added > 0` → `showToast("云盘音乐新增 \(added) 首")`；只更新名称/大小不提示。
- 失败：只 `DiagLog.log("cloudRefresh", "fail …")`；不 toast、不 handleSessionExpired、不动已有曲库。
- 期间换号 / 全盘扫描开始 / 退后台 / 登录失效 → 丢弃结果（guard `accountKey == keyAtStart && gen == scanGeneration && appIsActive && !isScanning`）。

### 2.3 触发（与 B 定稿一致）
- **onResume**：`onAppBecameActive()` → `onAppBecameActiveCloudRefresh()`（设置 `appIsActive=true`、启动 20s 定时器、立即 `schedule…("active", force:true)`）。
- **打开云盘音乐**：`selectPage(.library)` → `schedule…("open")`；`setLibraryTab` / 从抽屉打开 library → `schedule…("tab")`。
- **收藏同步完成后**：`syncNow` 的 `defer` 里 `if finishedOK { schedule…("sync") }`（上传成功 / 无需上传都算；失败不触发）。
- **前台每 20s**：`cloudFolderRefreshTimerTask` 循环 `Task.sleep(20s)`；仅 `appIsActive && authState == .loggedIn && !isDemo && !accountKey.isEmpty && !isScanning` 时执行。
- **登录 / 账号激活 / 全盘扫描结束**：`activateAccount`、`scan()` 结束后也 `schedule…`（保护条件自动跳过扫描中）。
- **离开前台停**：`RootView.onChange(scenePhase)` 的 `.background || .inactive` 调 `onAppEnteredBackground()` → `appIsActive=false`、cancel 定时器与 debounce；进行中刷新回来时因 `appIsActive=false` 丢弃结果。
- **防重入**：`cloudFolderRefreshRunning`（进行中不再发起；timer 直接 await，不重叠）；轻量触发 5s 节流；`schedule` 先 0.3s debounce（cancel 旧 pending）。
- 自动刷新不依赖 `settings` 开关 / 同步提示弹窗；B 的「云盘音乐新增 N 首」用普通 toast。

### 2.4 诊断 / 验收
- `GET /status` 新增 `cloudFolderRefresh { running, lastReason, lastAdded, lastUpdated, lastFiles, lastAt, appIsActive, scanRoot:"/", deletionApplied:false }`。
- `POST /action/cloud-refresh`：真机手动触发一次，返回 `{ok, songsBefore, songsAfter, added, updated, files, reason, scanRootIsCloudMusicFolder:false, deletionApplied:false}`（debug 触发会走同一轻量函数；`reason="debug"`）。
- `DiagLog`：`cloudRefresh reason=… files=… added=… updated=… total=…` / `skip … no /云盘音乐 folder` / `fail …`。

## 3. 单测（新增 2 条；总数 38）

`Tests/LogicTests.swift` → `CloudFolderRefreshLogicTests`：
1. `testAddsByFileIDUpdatesNameSizeAndNeverDeletes`：A 同名 fileId 改 name/size → updated=1；C 新 fileId 小 m4a → added=1；D 非音频忽略；C 重复出现只计一次；B 不在目录中仍保留（不删）。
2. `testSameFileIDNoChangeAndSizeFilters`：同 fileId 同 name/size → added=0/updated=0；900KB m4a 允许（<2MB 的新上传 320k）；160MB / txt 忽略。

## 4. 构建 / 验证

- 构建 run：**#50609588369**（commit `90b792f`，分支 `lx-sources`）：**success**，**38/38 单测通过**；IPA 2,466,071 字节 SHA-256 `4651bd423aff5179b624b0a3256cfb1659326dca1049823254323bb53b72dc22`（测试分支构建，未发布）。`lx-probe` job 同 run success。
- 首轮 B 构建 #50609282890（4d531ce）在新增单测上失败 2 处（同批目录里新 fileId 重复出现时第二条把刚加的 name 改掉）；已修 `CloudFolderRefreshLogic`：`seenNew` 命中直接跳过 → 90b792f 后 38/38 通过。
- 模拟器 UI：B 无界面改动；沿用 2.3.0 LX 快照 run **#50608015335**（commit `8924cdc`，28 屏 success）。B 的编译 / 单测由 build run 验证。
- **未实测（需真机云盘）**：真实账号 `/云盘音乐` 目录定位 + 轻量 list + 合并 + 新增 toast + 20s 定时 / 前台触发；因为 Actions 模拟器无天翼云盘登录态、demo 模式 `isDemo` 跳过。可在真机登录后：把一首新音频上传到 `/云盘音乐`（PC/Android）→ 切回 App 前台 / 手动 `POST /action/cloud-refresh` → 应见「云盘音乐新增 1 首」、曲库即时出现、`/status.cloudFolderRefresh.lastAdded=1`；不重启，不扫描；`/云盘音乐` 无该文件或上传失败时曲库保持不变（只日志）。
- **未实测**：删除收敛未实现（设计如此；iOS 扫描根为 `/`）；上传前查重未实现（iOS 无上传）；A 整理文件夹未实现。

## 5. 边界 / 未做

- 不新增 uploads / 共享字段；不改同步 schema（PC 为同步基准）。
- 不删除：iOS `scanRoot=/`；目录里消失的文件不会因为 B 被移除（等全盘扫描 / 后续 A 整理 / 删除机制按统一规则）。
- 不做上传 / 上传前查重（iOS 无上传）。
- A 云盘整理文件夹：未做；等 Android 最终规则（MOVE 收拢 `/云盘音乐`、保 fileId、同名同大小带状态保留目标否则替换、同名不同大小 `(2)/(3)`、完成后切本地扫描根；不写共享 JSON / 无墓碑 / 无锁）。
- 轻量刷新只看 `/云盘音乐` **直接子文件**（不递归子目录）；新上传若在子目录不会被 B 收录（PC/Android 上传直放该目录；全盘扫描仍覆盖）。
- 与全盘扫描并发：扫描中跳过；若扫描期间有 B 请求返回，`scanGeneration` 变化 → 丢弃。
- `library.json` 的 name/size 更新后，正在播放的 `currentSong` 旧值不会自动改名（下次播放用新值）；不影响文件可播性。
- 名称排序 / 同名合并由既有 `rebuildDisplay` 按现有设置重新计算。
