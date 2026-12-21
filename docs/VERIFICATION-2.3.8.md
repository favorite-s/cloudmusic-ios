# 验证记录 · 云盘音乐 iOS 2.3.8（同步慢排查与提速；不改 schema、不发布）

- 日期：2026-12-20
- 分支：`lx-sources`；版本 **2.3.8 (53)**；未 tag / 未 push main / 未发布；共享 schema 未改。
- 保留 2.3.7 口径：设备歌曲（下载/本机导入/在线试听）歌词/offset/chosen 只设备层、同步本地/远端都过滤；`mergeSameName` 默认 true（显式 false 保留）；迁移只补空；2.3.6 的搜索输入与整理规则。

## 0. 用户反馈 / 任务

用户：“iOS 那边会同步但是似乎有点慢”。PC 要求对照 Android 9.19.12 真机日志与 iOS 日志，定位慢在哪，并按清单优化（避免启动/回前台重复全量 sync、合并短时多次触发、文件未变跳过重写、超时/重试、主线程重活下放、增量刷新、UI 显示同步中/上次成功时间），给基线/优化后对比与真机待验项。

## 1. 基线（真机日志）

### Android 9.19.12（1033）diag.log（Android 同学提供）
- 手动无上传：list 21:40:17.366 → start 18.507（list→start 1.141s）→ needUpload=false 18.526 → ok 18.529 = **1.163s**（merge 19ms）。
- 手动有上传：list 48.005 → start 48.867（0.862s）→ 二次 list 49.308 → pre-upload re-read 49.866 → after list 52.065（pre-read→after 2.199s，含上传）→ delete old 52.236 → ok 52.237 = **4.232s**。
- 自动无上传：19.886 → 20.799 = **0.913s**。
- 扫描结束自动上传：52.560 → 57.476 = **4.916s**。
- 块耗时：根目录约 72 项 / 3 页 list 0.3–1.1s；pre-upload re-read 0.5–1.1s；WebUploader 上传 1.5–2.2s；after list ~0.2s；delete old ~0.2s。Android 本轮不改上传链路/合并逻辑。

### iOS 旧版（2.3.2 真机日志，同步引擎与 2.3.7 基本一致；2.3.7 只多设备行过滤）
- **2026-12-21 20:23 核验：用户真机实际运行的是 2.3.5 (50)**（`/status.version=2.3.5 build=50`，sync 无 `lastTookMs` 字段）——2.3.6~2.3.8 从未真正安装，所以 2.3.8 优化此前未被真机验证。2.3.5 现场同步日志（更贴近当前，同一旧同步管线）：
  - **启动/登录后上传**：account active 20:23:02.227 → sync start 03.742（1.515s）→ remote 06.575 → upload ok 10.679 = **sync 6.937s**（list+download 2.833s + 上传/after/delete 4.104s）；此前 20:22:05 bootstrap session expired → 20:23:02 重新登录（56s 是用户登录，不算同步）。
  - **回前台/上传**：23:25:17.998 → 19.552 remote → 27.600 upload ok = **9.602s**（cloudRefresh 21.155 同时 running）；紧接着 **23:25:30.137→30.957 = 0.820s** 无上传第二轮（旧版上传后连着又一轮）。
  - **改歌词**：chosen saved 23:26:25.797 → start 26.526（debounce 0.729s）→ remote 27.214 → upload ok 30.363 = **编辑后 4.566s；sync 3.837s**。
  - **手动无上传**：21:41:22.622→23.785 = **1.163s**；**自动无上传** 21:41:14.186→15.239 = **1.053s**。
  - **网络不稳/切换时**：20:27:46.055 start → **20:29:24.447 fail「请求超时」= 98.4s 才失败**（随后 20:29:40.363→42.035 = 1.67s 成功）；20:25:21.319→25:43.727 = **22.4s**（期间 debug server DefunctConnection/重启）→ 25:44.040 又立刻第二轮→25:45.930 = **1.89s**。→ 旧版多跳直链/90s resource 超时会把一次同步拖到 90s+；2.3.9 已把同步专用超时收紧（见 VERIFICATION-2.3.9）。
  - 另：2.3.5 日志有 `[lyric] auto ok 明天过后 source=酷狗 score=0.57`；无 `[search]`/`[life]`/`took` 日志（2.3.9 才加）。
- **启动**（18:47）：`[debug] server ready` 18:47:35.317 → `[auth] account active` 37.832（2.515s；getBriefInfo + 账号加载/rebuild）→ `[sync] start` 39.433（1.601s 后）→ remote 41.548 → delete old 43.975 → upload ok 43.982 → **从 server ready 到同步完成 8.665s；sync 本身 4.549s**。
- **无上传**（18:19:49.681→50.695）：**1.014s**（list+download+merge+apply）。
- **歌词改动**（18:48:07.603 chosen saved）→ sync start 08.384（**781ms debounce**）→ remote 09.812 → upload ok 11.985 → **编辑后 4.382s，sync 3.601s**。
- 其它上传 sync：18:20:16.443→19.910 **3.467s**；18:51:35.646→39.271 **3.625s**；18:47 的 4.549s。
- **最坏一次**：18:20:16.443→19.910（3.47s）后 **0.32s 又自动开始一轮** 20.232→33.744（**13.512s**；remote 22.000 后卡 11.74s 才 delete old 33.741 → upload ok 33.744）→ 连续两轮共约 17s。
- 2.3.7/2.3.8 现场日志：21:45 起 iPhone 锁屏/挂起，`8899` 超时/被拒；20:23 恢复后 `/status` 证实实际是 **2.3.5 (50)**，2.3.6~2.3.8 未安装。**2.3.9（含 2.3.8 改动）真机日志回填见 §4。**

## 2. 2.3.8 排查结论 + 改动

| 疑虑 | 结论/改动 |
|---|---|
| 下载/解析 | 旧版每次 sync 都 `listRootFilesAll → downloadFileData（多跳 302，逐跳 no-redirect 请求）→ decode → merge → apply`，即使远端文件与上次完全相同。**新增“未变化快路径”**：`latest.name == persistedSync.lastFile && syncedOnce && lastError.empty && !dirty` → 只做一次根目录 list，**不下载/不解析/不合并/不写库**。 |
| 本地改动要上传 | **远端未变 + 本地 dirty** → 跳过 download/merge/apply，直接走 pre-upload re-read → 上传（上传前 re-read + after-list 校验保留，不丢 PC 的防覆盖逻辑）。 |
| list 分页多 | 根目录约 72 项；旧 `listRootFilesAll` pageSize=60（iOS 约 2 页），Android 3 页。**pageSize 60→100**（B 已用 100 读取 1136 文件验证服务端支持）→ 根目录 1 页；一次上传路径 3 次 list 各省 1 页。 |
| 上传链路 | `uploadRootFile` 原来 **6 个串行 RTT**：getBriefInfo → getRsaKey → initMultiUpload → getMultiUploadUrls → PUT → commit。**getBriefInfo 与 getRsaKey 并发**（→5 个串行阶段）。 |
| 上传后清理 | 原来 after-list（校验新名单）后**逐个串行** delete old。**after-list 与旧名单并发 delete**；仍校验 after 中存在新名单。 |
| 短时多次触发/连续两轮 | 旧 `scheduleSync` 只要 sync 运行就 `syncAgain=true`：回前台/定时/关播放页都会在首轮后 0.3s 再排一轮（旧日志 13.5s 那次的来源背景）。新增 `syncStartedChangedAt`：**只有 sync 期间本地数据真的变化（changedAt 前进）才 syncAgain**；新鲜度触发直接跳过。手动在同步中点击不再排额外轮。本地改动 debounce **0.7→0.4s**。 |
| 启动/回前台重复全量 | `activateAccount` 原来无条件 `scheduleSync(0.25)`；现在 `needsForegroundSyncCheck(30) || dirty` 才排，否则日志 `startup sync skipped (recent)`；`dismissPlayer` 不再触发 sync；`onAppBecameActive` 仍 ≥60s 才检查；周期任务（120s）仅前台 appIsActive；都走“未变化快路径”。 |
| B 刷新抢网络 | 旧：回前台 B（`/云盘音乐` 1136 文件约 12 页）与 sync 同时起；sync 完成后又立即 B。现在 `scheduleCloudFolderRefresh` / `refreshCloudFolderLight` / 定时器在 `syncIsRunning || syncInProgress || dirty || 前台即将 sync` 时让路；sync 完成后不再立刻 B（20s 定时器/下次回前台补）。 |
| 文件未变化重写 | `applyMergedSyncResult` 原来每次 sync 都写 favorites / deleted / chosen / offsets 四个文件并可能 reload。现在逐项比较：**仅变化项才写盘/赋 @Published**；`rebuildDisplay` 仅收藏/墓碑/删除确实变化时；lyrics/offset 仅账号行确实变化时 reload（设备行过滤变化不触发）。 |
| 主线程重活 | 网络 await 本身不占主线程；集中看 decode/merge/apply/rebuild。新增分阶段耗时日志（`list/download/merge/apply/upload/afterDelete/took`、`rebuildDisplay` ≥8ms 时 `[perf] rebuildDisplay ... took=...ms`）供真机判断；`apply` 不再无变化写盘；sync 后不再叠 B。收藏变化时 `rebuildDisplay` 仍按需（提供完整正确性）；日志可量化它是否秒级瓶颈。 |
| 超时/重试 | 同步名单下载单次请求 25→**15s**（小 JSON），仍 2 次尝试；整轮失败重试 15/45/120s 保留；pre-upload re-read/after-list 防丢校验保留。 |
| 等待不可见 | 云盘音乐页状态行右侧新增同步胶囊：**同步中… / 已同步 HH:mm / 同步失败 / 同步**，可点击 = 立即同步（正在同步时禁用）；收藏页副标题改为“已同步 HH:mm / 同步中… / 同步未生效”，原同步按钮保留；设置页原状态行。`/status.sync` 增 `lastTookMs`、`lastTrigger`。 |
| 耗时基线可见 | `DiagLog`：`[life] active/background`、`[sync] startup/foreground trigger`、`up-to-date skip ... list=..ms`、`remote file ... list=..ms download=..ms`、`merge=..ms apply=..ms`、`pre-upload list unchanged list=..ms`、`upload ok ... upload=..ms afterDelete=..ms took=..ms`、`no upload needed ... took=..ms`、`fail ... took=..ms`。 |

### 修改文件（2.3.8）
- `Sources/AppModel+Sync.swift`：快路径（未变化跳过/远端未变跳过下载）、同步期间 only-dirty syncAgain、防重复触发、pre-upload/after/delete 并行、耗时日志、apply 增量落盘、B 触发移除、`lastTookMs/lastTrigger`。
- `Sources/CloudClient.swift`：`listRootFilesAll` pageSize 100；上传 getBriefInfo+getRsaKey 并发；下载 timeout 25→15s。
- `Sources/AppModel.swift`：`syncStartedChangedAt`、`syncLastTookMs/Trigger`、启动条件触发、dismissPlayer 不触发、`syncStatusShort` 带“同步中/已同步 HH:mm”、rebuildDisplay 耗时日志。
- `Sources/AppModel+CloudRefresh.swift`：B 让路 sync（running/inProgress/dirty/前台即将同步）；sync 期间不开 B；`[life]` 日志。
- `Sources/UI/MainScreen.swift`：云盘音乐页同步胶囊（状态+手动同步）；收藏副标题时间。
- `Sources/DebugServer.swift`：`/status.sync.lastTookMs/lastTrigger`。
- 版本 2.3.8 (53) + workflow assert。

### 预期提速（按已知块耗时；真机 2.3.8 实测见 §4）
- **无变化 sync（启动/回前台/定时/手动已最新）**：旧 ~1.0–2.0s（list 2页 + download 多跳 + merge/apply + 写盘）→ 新 **只 1 页 list**，按 list 0.3–0.7s → 预计 **~0.4–0.9s**，不再下载/写盘。
- **收藏/歌词变更上传**：旧端到端 ~4.4s（debounce 0.78 + list 2页 + download + merge + pre-list 2页 + 上传6串行 + after-list 2页 + delete 串行）→ 新 0.4s debounce + list 1页 + 跳过 download/merge + pre-list 1页 + 上传 5串行（brief/RSA 并行）+ after-list 与 delete 并行 → 预计 **~2.2–3.2s**（约省 1.2–1.8s）。
- **启动**：旧 ready→sync ok 8.665s（其中 sync 4.549s）→ 新：30s 内刚同步过且不 dirty 直接跳过；否则 1 页 list 的快路径 → 预计同步段 **~0.4–1.0s**，ready→完成 ~3.5–4.5s。
- **回前台**：旧会跑全量 sync + B 并发 → 新只 1 页 list 快路径 + B 让路（20s 定时器再补）。
- 真机回填需要用户把 2.3.8 打开保持前台，触发一次冷启动/回前台/手动同步/收藏变更，读 `/logs` 与 `/status.sync.lastTookMs`。

## 3. 构建 / 单测 / 快照

- 构建：**#50634049965**（commit `3f1e463`）**success，45/45 单测**（2.3.8 只改 App 同步/UI，不新增 Logic 测试）；IPA **2,457,910 字节** SHA-256 `36bffc4bcbf2299c45c350b9466e7347f7d55bea32e41a3d0836e0d9215090ae`；zip 2,445,725 字节 SHA-256 `db8371aa046bfc1e2cfa9619f9b23a7daa09382fab9b80574738cde86218e78d`（测试包，不发布）。
- 快照：**#50634056151**（commit `3f1e463`）**success，27 屏**；`01-main.png` 云盘音乐页显示「已同步 14:00」胶囊；`02-favorites.png` 副标题显示「5 条收藏 · 合并后 5 首 · 已同步 14:01」+ 同步按钮；`05-settings` / `12-search` / `24-lyric-search` 正常；LX 烟测 17/17、晴天 27 条 3232ms、qs 320k m4a 3308ms `isPlaying=true` `error=""`。
- 之前构建 #50633646634（1715888）success 45/45；#50634049965 为加入 B 让路与 `/status` 字段后的最终构建，以最终为准。

## 4. 2.3.8 真机回填（待装）

> 当前 iPhone 锁屏挂起，调试地址超时；以下待用户装 2.3.8 后按日志回填：
> - 启动：`[life] active`/`[auth] account active` → `[sync] startup trigger` → `up-to-date skip ... list=..ms` → `took=..ms`（或 `startup sync skipped`）
> - 回前台：`[life] active` → `foreground trigger` → `up-to-date skip ... took=..ms`
> - 手动无变化：`start`(manual=true) → `up-to-date skip ... took=..ms`
> - 收藏变更：`[favorite] toggle` → `start` → `local dirty, remote unchanged -> skip download list=..ms` → `pre-upload list unchanged list=..ms` → `upload ok ... upload=..ms afterDelete=..ms took=..ms`
> - 另验：设备歌排除账号同步、merge 默认 true、搜索/整理回归、B 不再抢同步。

## 5. 真机待验项

1. 冷启动（距上次同步 >30s）：启动后首轮 sync 是否只 list 一页并快速完成；30s 内重启应跳过。
2. 锁屏 2 分钟后回前台：只 list 一页；B 不抢网络（20s 后再刷新）。
3. 云盘音乐页胶囊显示：同步中… / 已同步 HH:mm；点胶囊能手动同步；收藏页副标题显示上次成功时间。
4. 改一次收藏/歌词：0.4s 后开始；日志显示跳过 download；上传/after/delete 耗时；toast 正常；另一台设备能看到。
5. 两台设备交替改：远端名单变了时仍下载+合并+必要时上传（pre-upload re-read 保留），不覆盖对方变更。
6. 无网络/超时：下载 15s×2 后失败退出，自动重试 15/45/120s 不形成死循环；手动失败有 toast。
7. 回归 2.3.7：已下载歌改词/offset 不同步账号；收藏仍同步；merge 默认 true；整理/搜索/页面过渡正常。
