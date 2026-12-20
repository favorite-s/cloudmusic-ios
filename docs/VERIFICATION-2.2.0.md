# 验证记录 · 云盘音乐 iOS 2.2.0（本地音乐 / 本机导入 / 已下载 / 设备歌词 / 账号归属）

- 日期：2026-12-20（Asia/Shanghai）
- 仓库：https://github.com/favorite-s/cloudmusic-ios （`main`，public；tag `v2.2.0`）
- 代码提交：`70f7a35a2c77d5702a0a33bd63fc795a541bb8c3`（再之后只有文档 / 截图提交不改代码；24 屏截图 run 跑在 `f7f352e…`，最终 `70f7a35` 只改抽屉「本地音乐」计数为 `localMediaCount` = 下载 + 本机导入，见 §4 说明）
- 版本：**2.2.0 (40)**，Bundle ID `com.yunpanyinyue.cloudmusic`，iOS 16.0+
- 2.1.0 的手势 / 平滑扫光 / 底栏 / 播放页下方 / id-first 收藏排序（含 strict-id）已并入本版，记录见 [`VERIFICATION-2.1.0.md`](VERIFICATION-2.1.0.md)；2.0.2 ATS 修复见 [`VERIFICATION-2.0.2.md`](VERIFICATION-2.0.2.md)。
- 2.2.0 需求来自用户（经 PC / Android 会话多轮对齐）：导航改名与固定顺序；我喜欢的 / 云盘音乐跟账号；下载到本机的音乐与歌词跟设备；本地音乐 = 下载歌曲 + 本机导入 + 歌词；已下载 = 云盘下载管理 / 文件；下载歌曲配 / 带歌词；退出 / 换号仍可看可播。

## 0. 最终口径（三端对齐，用户确认）

| 对象 | 归属 | 说明 |
|---|---|---|
| 云盘音乐 | 账号 | 扫描库 `accounts/<key>/library.json`；原「本地音乐」改名；tab 为 **云盘音乐 / 我喜欢的** |
| 我喜欢的 | 账号 | 既有 owner + 云同步；退出清内存，重登从云盘名单恢复 |
| 已删除 | 账号 | 既有 owner + 云同步 |
| 最近播放 | 设备 | `recent.json`；解析当前云盘库 → 已下载 → 本机导入，解析不到过滤 |
| 本地音乐 | 设备 | **云盘手动下载（done）+ 本机导入 / 原有音频** + 设备歌词；与账号无关 |
| 已下载 | 设备 | **仅云盘手动下载的管理 / 文件页**；记录 / 文件在账号之间共用 |
| 自动滚动缓存 | 账号 | `accounts/<key>/audio` 等（本就按账号） |

- 抽屉固定顺序：**云盘音乐、我喜欢的、最近播放、本地音乐、已下载、已删除**（之后设置 / 打赏 / 外观）。
- 旧全局 `library.json` 仅迁移给**上次登录的同账号**（`previousKey == key`）；换号不会把旧库给新账号；账号无库时自动扫描。
- 下载 / 导入歌曲的歌词 / 偏移是**设备层 canonical**（`local_lyrics.json` + 同名 `.lrc`）；账号层不能覆盖它；登录且该 id 仍在当前账号云盘库或收藏中时，镜像 chosen / offset 到账号层并参与共享同步；`local:` 开头的本机导入 id 不写账号 / 不参与云同步。

## 1. 云构建（GitHub Actions）

- 运行：**#50586817327** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50586817327
- 结果：**success**（build + tests + package）
- Artifact `CloudMusic-unsigned-ipa`（ID `17350176486`）：
  - `CloudMusic-2.2.0-unsigned.ipa`：**2,097,013 字节**
  - SHA-256：`05aa5212a14ae7ee29d6503264a522ce46087b3b08b40da293d8f70d102a5c25`
  - 原始 zip：`CloudMusic-2.2.0-ipa.zip`，2,087,612 字节，SHA-256 `49c12717b8999a62e583aeaab6712fa21e0676ac45397dd4b9636fc6795494a4`
- Artifact `CloudMusic-build-logs`（ID `17350445459`）：`ios-logic-tests.log` 35/35 通过。
- `project.yml`：2.2.0 / build 40；`AppModel.appVersion = "2.2.0"`, `appBuild = "40"`；Info.plist ATS / 本地网络 / 后台音频未变。
- 构建过程：2.2.0 的 `aeee5c8`、`e7851a8`、`7d3e8ea`、`f7f352e`、`70f7a35` 均 success。最终 `70f7a35` 含安全迁移、本机导入、演示与抽屉计数修正。**35 个单测全过**（Crypto 4 / Lyrics 3 / NameLogic 13 / Sync 15；2.2.0 未新增纯逻辑测试，主要改动为文件 / 账号 / UI 集成，见验证边界）。

## 2. 2.2.0 代码改动（文件级）

- **`Sources/Storage.swift`**：`AppPaths.libraryFile(key)` → `accounts/<key>/library.json`；`migrateLegacyLibraryIfNeeded(key, previousKey:)`（仅同账号迁移）；`localMusicDir`（Documents/本地音乐）、`localCoversDir`、`localLyrics`（local_lyrics.json）；ensureDirectories 纳入。
- **`Sources/Models.swift`**：`DeviceLyricsState { chosen, auto, offsets }`（Codable 容错；设备歌词层）。
- **`Sources/AppModel.swift`**：`AppPage.localMusic`；`localSongs / localMusicFiles / deviceLyrics / isLocalOnlyMode`；init 不再读全局 library，改读 deviceLyrics 并 `refreshLocalMusic`；`applyAccountIdentity` 加载账号库、`migrateAllDownloadedLyricsToDeviceIfNeeded`；logout 保留账号库文件；`rebuildDisplay` 本地音乐 = 下载 + 导入、最近播放设备解析、已下载设备级；locate 支持本地音乐；`toggleFavorite` 拒绝本机导入。
- **`Sources/AppModel+Local.swift`**：本机导入扫描 / 导入（security-scoped 拷贝 + 同名 .lrc）/ 删除；`isLocalImportedSong / isDeviceOwnedSong / localMediaCount / hasDeviceMedia`；`refreshLocalMusic`（`local:<md5(相对路径)>` 稳定 id）；`localMusicSongs`（下载 + 导入）；`downloadedSong(s)`；`recentDisplaySongs`；`enter/exitLocalOnlyMode`；`writeLyricSidecar / saveDeviceLyrics`。
- **`Sources/AppModel+Lyrics.swift`**：`offset(for:)`、`shouldMirrorDeviceLyric`、`migrateAccountLyricsToDeviceIfNeeded`、`migrateAllDownloadedLyricsToDeviceIfNeeded`、`storeAutoLyric`、`prepareDeviceLyricsAfterDownload`；`loadLyrics` / `reloadCurrentLyricsFromStore` 对设备歌曲优先设备层；`useChosenLyric` 写设备 chosen + `.lrc`；`adjustLyricOffset` / `resetLyricOffset` 写设备 offsets；镜像账号同步条件。
- **`Sources/AppModel+Downloads.swift`**：`localAudioURL` 加入本机导入；`handleDownloadButton` 拦导入歌曲；`finishDownload` 调用 `prepareDeviceLyricsAfterDownload` + 预热封面；`removeDownload` / `finishDownload` 后刷新本地音乐 / 已下载列表。
- **`Sources/CoverStore.swift`**：`localCoversDir` 设备封面副本（cached 回退；store 双写；空账号也能读写）。
- **`Sources/AppModel+Player.swift`**：`restorePlaybackIfNeeded` 可恢复下载 / 导入歌曲与队列；offset 走 `offset(for:)`。
- **`Sources/AppModel+Sync.swift`**：回前台时本地音乐页刷新导入目录。
- **`Sources/App.swift`**：`loggedOut && isLocalOnlyMode → LocalOnlyRoot`。
- **`Sources/DebugServer.swift`**：`pageName` 加 localMusic；`/status` 加 localSongs / localMediaCount / localOnlyMode / deviceLyricsChosen / deviceLyricsAuto / deviceLyricsOffsets / hasDeviceMedia。
- **`Sources/UI/MainScreen.swift`**：
  - 抽屉重排 / 改名（云盘音乐、我喜欢的、最近播放、本地音乐、已下载、已删除）；tab「本地音乐」→「云盘音乐」；
  - 「本地音乐」页（下载 + 导入 + 设备歌词 badge；「导入」文件选择器；「下载管理」入口；排序；空态；长按换词 / 编辑 / 删除文件或本机导入）；行标「已下载 / 本机导入」；
  - 已下载页保持下载管理 / 文件；
  - `LocalOnlyRoot`（未登录本地模式：本地音乐 / 已下载 + 登录 / 换号）；
  - `SongRow`：本地音乐行隐藏下载 / 心形，改为「歌词 / 配歌词」badge；context menu 适配。
- **`Sources/UI/WelcomeLogin.swift`**：设备有内容时显示「本地音乐 / 已下载（本机 N 首）」入口 + 说明。
- **`Sources/UI/DemoSupport.swift`**：`localmusic`、`welcomelocal` 演示；设备歌词 / 本机导入演示；封面写 localCovers。
- **`.github/workflows/ui-snapshots.yml`**：版本断言 2.2.0；新增 `22-local-music`（带 -uiDebugServer 供烟测）与 `23-welcome-local`。

## 3. 核心流程说明

### 3.1 本地音乐（设备级）
- 数据源：`downloadedDoneSongs()`（`downloads.json` 中 state=done、按 updatedAt 新→旧；当前账号库有同 id 时取曲目元数据，否则用记录的 name/size fallback）+ `localSongs`（`Documents/本地音乐` 递归扫描，`local:<md5(相对路径)>`，同名 .lrc 种子到设备 auto）。
- 默认顺序：下载新→旧，再按导入相对路径；`排序` 按钮对合并列表应用 按歌名 / 歌手 / 大小；`搜索` 只过滤。
- 播放：`localAudioURL` 下载 → 导入 → 账号滚动缓存 → 网络；播放队列 = 当前 visibleSongs（混合来源）；`restorePlaybackIfNeeded` 兼容。
- 行尾 badge：`deviceLyrics.chosen[id]` 或 `deviceLyrics.auto[id]` 存在 →「歌词」（点按打开换歌词 / 编辑）；否则「配歌词」（点按直接进换歌词搜索）。长按：换歌词 / 编辑歌词；已下载 → 删除下载文件；本机导入 → 删除本机导入文件（音 + .lrc + 设备歌词 + 最近播放项）。
- 导入：`fileImporter`（UTType.audio + 各扩展名，多选）→ 安全作用域拷贝至 Documents/本地音乐（重名加 `(2)` 后缀）；同名 .lrc 一并拷贝；toast「已导入 N 首到本地音乐」；文件 App 可见（UIFileSharing / LSSupportsOpeningDocumentsInPlace 既有）；回到前台本地音乐页会重新扫描目录。

### 3.2 已下载（设备级管理 / 文件）
- `rebuildDisplay .downloaded` 只用 done 记录 + 当前库 fallback；**不依赖当前账号 library**；换号后仍列出 / 可播（`localAudioURL` 按 songId 命中 Documents/云盘音乐下载）。
- activeDownloadsPanel：下载中 / 队列 / 暂停 / 失败 + 暂停 / 继续 / 取消；done 行带下载状态 / 心形 / 长按删除下载文件 / 从曲库删除（仅当前账号库歌曲）。
- 与「本地音乐」同一批 done 数据，但角色不同：本地音乐是听歌 + 歌词，已下载是下载管理 / 文件。

### 3.3 下载歌曲配 / 带歌词（设备级）
1. 下载完成 → `prepareDeviceLyricsAfterDownload`：
   - 先 `migrateAccountLyricsToDeviceIfNeeded`：账号 chosen → 设备 chosen；否则账号 meta 缓存 → 设备 auto；账号 offset → 设备 offset（只补空，不覆盖设备层）；写 `.lrc`。
   - 若设备层仍无歌词：后台 `LyricProviders.fetchBest(title, artist, duration: 0)` → 设备 auto + 同名 `.lrc`（`downloadsDir/<基名>.lrc`）。
2. 登录 / 激活账号：`migrateAllDownloadedLyricsToDeviceIfNeeded` 为所有既有 done 下载补迁账号歌词，避免升级后已下载歌曲显示“待配词”。
3. 播放设备歌曲：`loadLyrics` 读设备 chosen → 设备 auto（30 天新鲜度）→ 自动抓取；自动抓取结果写设备层；账号 meta 不参与覆盖。
4. 换词 / 编辑：`useChosenLyric` 写设备 chosen + `.lrc`；若登录且当前账号库 / 收藏仍包含该 id（且不是 `local:` 导入）同时镜像账号 chosen + meta + 标脏同步。
5. 偏移 ±0.5s / 长按归零：`adjustLyricOffset` / `resetLyricOffset` 先写设备 offsets；仅满足镜像条件时写账号 offsets + 同步。
6. `reloadCurrentLyricsFromStore`（云同步合并后）对设备歌曲只读设备层 → 账号层无法覆盖设备层。
7. 本机导入音频：`local:` id 永不镜像 / 不同步；只写设备层 + 同名 `.lrc`（Documents/本地音乐 旁）。

### 3.4 账号库（per-account）
- `applyAccountIdentity`：`previousKey = accountKey` → 设置新 key → 旧全局 library 仅当 `previousKey == key` 时迁移到 `accounts/<key>/library.json` → 读该文件为 songs → `migrateAllDownloadedLyricsToDeviceIfNeeded` → 认证后 `rebuildDisplay` / `restorePlayback`。
- 账号无库（songs 为空）→ 自动 scan；有库 → 不自动重扫，scheduleSync。
- `scan()` 保存到开始扫描时账号的 `libraryFile(keyAtStart)`；退出保留账号文件、清内存 `songs`；换号加载各自库。
- 我喜欢的 / 已删除：既有 owner 与云同步不变；退出时清内存 / 清 owner 文件；重登后云盘名单恢复。
- 最近播放：设备级 `recent.json` 不随退出清空；`recentDisplaySongs` 按 当前云盘 active → 已下载 → 本机导入 解析（再 name+size fallback）；云盘项仍套 `plan.localRepByRawId`；解析不到过滤。

### 3.5 退出 / 换号本地入口
- `logout` / 会话失效 → authState loggedOut；`isLocalOnlyMode=false`；若设备有下载或导入（`hasDeviceMedia`）→ Welcome 显示「本地音乐 / 已下载（本机 N 首）」。
- `enterLocalOnlyMode()` → `LocalOnlyRoot`：`LibraryPage` + `PlayerBar` + `NowPlayingView`；`guestTabs` 本地音乐 / 已下载；标题栏返回 / 「登录 / 换号」→ `exitLocalOnlyMode`（停止播放、回 Welcome）；`RootView` 根部 sheet / fullScreenCover / toast / 支持浮层均可用。
- 本地模式无账号：`localAudioURL` 命中下载 / 导入；设备歌词 / 封面设备副本可读；换词 / 编辑 / 偏移写设备层；本机导入不参与收藏 / 同步；已下载页重试下载等需要登录的操作会沿用既有登录提示。
- 登录任意账号后：抽屉正常显示；已下载 / 本地音乐仍设备级；云盘音乐显示该账号库。

## 4. 模拟器 UI 走查（24 屏）

- Workflow：`.github/workflows/ui-snapshots.yml`；运行：**#50585834310** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50585834310
- 状态：**success**（24 张截图 + 7 个 debug 证据文件）；`22-local-music` 为本地音乐（2 已下载 + 2 本机导入；一条「歌词」/ 一条「配歌词」badge；底部播放条）；`23-welcome-local` 为退出后欢迎页本地入口；`00-welcome` 保持无设备内容时的欢迎页。
- 说明：该 24 屏 run 跑在 `f7f352e`；最终 `70f7a35` 只改抽屉「本地音乐」计数 `doneDownloadCount → localMediaCount`（下载 + 导入）。演示 run 的 `07-drawer` 时本机导入尚未发生（`localSongs=0`），所以截图与新代码画面一致。`13-login` 在该轮网页登录页加载到一半（页面被裁切）；`LoginView` 2.2.0 未改，文档 / 交付用 2.1.0 的正常登录页截图，并在 `先看这里` 注明。
- 关键变化：`01-main` tab 为云盘音乐 / 我喜欢的；`07-drawer` 顺序；`10-downloaded` 下载管理；`22-local-music` 新页；`23-welcome-local` 新入口；`20-settings-debug` / 烟测 `version == 2.2.0`。
- 24 张：`00-welcome`、`01-main`、`02-favorites`、`03-player`、`04-lyrics`、`05-settings`、`06-settings-light`、`07-drawer`、`08-light-player`、`09-support`、`10-downloaded`、`11-deleted`、`12-search`、`13-login`、`14-settings-library`、`15-settings-cache`、`16-settings-sync`、`17-settings-diagnostics`、`18-settings-about`、`19-scanning`、`20-settings-debug`、`21-main-playing`、`22-local-music`、`23-welcome-local`。
- 在线调试烟测（同 2.1.0）：`/status` 断言 `version=2.2.0`、`/songs` 首条 demo-01、`POST /action/play` 成功、`/screenshot.png` 为 PNG；输出 `DEBUG_SMOKE_OK`。
- 2.1.0 首轮截图 run #50582335226 的烟测失败（21 屏未带 `-uiDebugServer`）已在 2.1.0 记录说明；2.2.0 的 `22-local-music` 带 `-uiDebugServer`，烟测复测成功。

## 5. 真机复测清单（装 2.2.0 后）

1. 覆盖安装 `CloudMusic-2.2.0-unsigned.ipa`（同 Bundle ID，数据保留；先别卸载）。
2. **升级迁移**：首次打开应直接显示 2.0.2 的云盘库（`/status.library.songs` 仍 1137 左右，不因升级自动重扫）；账号库文件在 `accounts/<key>/library.json`。`/status.version == "2.2.0"`、`/status.build == "40"`。
3. **我喜欢的排序**：`/status.library.favoriteMatched` 应从 50 → 33（strict-id）；`/songs?scope=favorites` 对照 PC 的 `favorites-sort-actual-pc-merge-false.json`（30 行）；代表 id `摄影艺术=523621285785826357` 等。原有 2.1.0 排序验证见 `VERIFICATION-2.1.0.md`。
4. **本地音乐页**：抽屉「本地音乐」→ 应列出已下载完成歌曲 + 本机导入；行标「已下载 / 本机导入」；badge「歌词 / 配歌词」；点「导入」从文件选音频（mp3 / flac / m4a 等）→ 出现在列表，选同名 .lrc 自动读取；播放；长按换词 / 编辑 / 删除；搜索 / 排序；`/status.library.localSongs`、`localMediaCount`。
5. **已下载页**：仍是下载管理 / 文件；退出 / 换号后仍在；只有 done 记录 + active 面板；不依赖当前账号库。
6. **下载配歌词**：新下载一首（在线时）→ 完成后 `deviceLyricsAuto/Chosen` 增；下载目录有同名 `.lrc`；本地音乐 badge「歌词」；播放显示歌词；换词 / 编辑 / 偏移后再退出重进仍在，`.lrc` 同步更新；账号层同步合并不会覆盖设备层。
7. **退出 / 换号**：设置 → 退出登录 → 欢迎页出现「本地音乐 / 已下载（本机 N 首）」→ 进入可看可播（下载、导入、设备歌词、封面）；云盘音乐 / 我喜欢的 / 已删除界面隐藏。登录另一账号 → 云盘音乐应是新账号的库（无则自动扫描），已下载 / 本地音乐 / 设备歌词仍在；再登录回原账号 → 原云盘库恢复（无需重扫）。
8. **最近播放**：设备级；切换账号后仍显示设备历史中能解析的（当前云盘库 / 已下载 / 本机导入）；解析不到的过滤。
9. **2.1.0 回归**：封面 / 歌词页手势、扫光、底栏、播放页下方、我的喜欢顺序；2.0.2 同步 / 在线调试。
10. 异常时：设置 → 诊断与日志；在线调试 `/status`（新增设备字段）、`/logs`、`/screenshot.png`。

## 6. 对拍 / 协作记录

- 2.1.0 strict-id 与 id-first：PC 会话 `session-fc04ea8b…`、Android `session-2b404c39…` 确认 id 唯一权威；iOS `favoriteMatched` 已改 strict-id；固定向量 `g2,h1,999,900,800,1000,700,z0,600` 单测通过；PC 更新 28 组（merge=true）与 30 行（merge=false）顺序；Android 真机 28 组逐项一致。iOS 真实 33 条待装 2.2.0 后与 `favorites-sort-actual-pc-merge-false.json`（30 行）逐项核对（当前 iOS mergeSameName=false）。
- 2.2.0 最终口径：用户经 PC 确认「本地音乐 = 下载 + 导入 + 歌词；已下载 = 下载管理 / 文件」；PC 加扫描本地音乐、Android 用 SAF 导入；iOS 用 Files / 文件选择器 + Documents/本地音乐；归属 / 歌词设备层 / 最近播放 / 镜像条件三端一致。

## 7. 验证边界

- **已实测**：2.2.0 云构建 success；35/35 单测；24 屏模拟器截图（含本地音乐 + 欢迎页本地入口）；2.2.0 在线调试烟测（version/build、songs、play、remote screenshot）；2.1.0 手势 / 扫光 / 底栏 / 排序的模拟器视觉与单测。
- **未实测 / 需真机**：真实账号安装 2.2.0 后账号库迁移与换号流程；文件选择器导入（模拟器演示用种子文件，未走系统文件选择器 UI 自动化）；下载完成自动抓歌词的真实网络链路；退出 / 换号后本地歌词 / 封面设备层的实际显示；真实 33 条收藏在 2.2.0 上的 30 行顺序；扫光流畅度 / 手势触摸体验（无 XCUITest）。
- 单测未覆盖文件系统 / 选择器 / 跨账号切换；这些由模拟器截图 + 真机复测清单验证。若导入 / 设备歌词有异常，优先看 `/status.library` 新字段与 `diag.log` 的 `local` / `lyric` / `download` 日志。
- 兼容：覆盖安装保留数据；旧全局 library 只在同账号登录时迁移；换号不串库；如旧账号从未升级过且已退出，旧库不迁移（安全优先），首次登录该账号会重新扫描。
