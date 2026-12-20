# 验证记录 · 云盘音乐 iOS 2.2.3（左右滑切歌单 / 左缘右滑返回 / 设置与滚动卡顿修复）

- 日期：2026-12-20（Asia/Shanghai）
- 仓库：https://github.com/favorite-s/cloudmusic-ios ；tag `v2.2.3`
- 代码提交：`1ffc41fc71c7fa282eaddac8ee022f32943fb6da`（再之后只有文档 / 截图）
- 版本：**2.2.3 (43)**；Bundle ID `com.yunpanyinyue.cloudmusic`；iOS 16.0+
- 上一版 2.2.2：per-song 歌词 / 偏移 + 三端统一、同步提示弹窗、锁屏当前歌词、media type → [`VERIFICATION-2.2.2.md`](VERIFICATION-2.2.2.md)；2.2.1 / 2.2.0 见各自文档。

## 0. 本轮用户反馈

1. **首页不能左右滑动到「我喜欢的」**（云盘音乐 ↔ 我喜欢的 两个 tab 只能点）。
2. **封面 / 歌词页没有系统返回**：希望像 iOS 一样**屏幕左侧右滑返回**。
3. **点击设置、上下滑动真么卡**；要求看日志、审查全部代码找原因并修。

## 1. 云构建

- 运行：**#50593220993** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50593220993
- 结果：**success**
- Artifact `CloudMusic-unsigned-ipa`（ID `17352777215`）：
  - `CloudMusic-2.2.3-unsigned.ipa`：**2,118,005 字节**
  - SHA-256：`b297e0d90acf23b333079fcf14229816fc531aa76eb49104ce0c7ffcbfc5b371`
  - `CloudMusic-2.2.3-ipa.zip`：2,108,475 字节；SHA-256 `8be35bd6cde20a8e593a1b3ac4d5038c22cd2974450a24a3505fc577a19a150c`
- Artifact `CloudMusic-build-logs`（ID `17352652726`）：**36/36 单测**通过。
- 构建过程：`07e3de5`（50592863057）被后续 push 取消；`1ec17fe`（50592887517，手势）success；最终 **`1ffc41f` — #50593220993**（手势 + 性能修复）出包。

## 2. 两个手势

### 2.1 云盘音乐 ↔ 我喜欢的：左右滑动
- `LibraryPage` 外层 VStack 加 `.simultaneousGesture(libraryTabSwipe)`（`DragGesture(minimumDistance: 24, coordinateSpace: .global)`）：
  - 仅在 `model.page == .library && !model.isLocalOnlyMode` 生效；
  - 阈值：`abs(dx) > max(64, abs(dy) * 1.5)`（横向主导才切换；上下滑仍只滚列表）；
  - 在「云盘音乐」tab 左滑 → `setLibraryTab(.favorites)`；在「我喜欢的」tab 右滑 → `setLibraryTab(.local)`；同一 tab 再向外滑无动作；
  - Haptic + spring(0.32, 0.86) 切 tab；与 tab 按钮的 matchedGeometry 胶囊动画一致；搜索框 / 行点击 / 长按 / 导入 / 排序等原有交互不受影响（simultaneous）。
- 仅两个 tab 之间；最近播放 / 本地音乐 / 已下载 / 已删除页不参与左右滑。

### 2.2 正在播放（封面页 / 歌词页）：屏幕左缘右滑返回
- `NowPlayingView` 是 ZStack 覆盖层，不是 NavigationStack，系统 interactivePopGesture 本来不生效；在根 ZStack 加 `.simultaneousGesture(DragGesture(minimumDistance: 18, coordinateSpace: .global))`：
  - `isEdgeBackSwipe`：`startLocation.x <= 36`（屏幕左缘 36pt）+ `translation.width > 64` + `abs(width) > abs(height) * 1.4`；
  - **按系统返回层级**：在歌词页 → `closeLyricsPage()` 回封面页；在封面页 → `model.dismissPlayer()` 回首页（与左上向下箭头、播放页 spring 动画一致）；
  - 原有封面页点上半区 / 上滑进歌词、歌词页点空白 / 顶部下滑回封面、歌词行点句、纵向滚动全部保留（手势条件互斥：上滑/下滑要求纵向主导；左缘右滑要求横向主导且起点在左缘）。
  - 不改变左上向下箭头；不引入导航控制器。

## 3. 真机日志 + 全代码审查：为什么点设置 / 上下滑卡

### 3.1 真机现场（只列技术事实，不记录账号 / 真实歌名）

- `/status`：`version=2.2.2 build=42`，`page=library`，`library.songs=1137`、当前列表 671 首（合并同名设定），正在播放（`isPlaying=true`，本地缓存源）、`currentLine=32`、歌词 56 行；`lyricsOffsets=9`、`chosenLyrics=16`；debug server 正常。
- `/logs`（14:43–14:47）同时发生：
  - 播放中每 0.1s 的 progress（10Hz）在跑；
  - 缓存完成：`cache done … 23.8 MB`、`cache done … 59.3 MB`，紧跟 `cache trim removed=1/2 left=127.4/129.3 MB`；
  - 2 分钟同步：`sync start 14:46:50 → remote file 14:47:04`（网络等 14s）→ `no upload needed`；14:27 / 14:34 / 14:44 也各有 `no upload needed`；
  - 14:43 有 `player fail retry=0: 这项操作无法完成` 后自动重试成功；下载/缓存与换歌同时。
- 结论：不是单个页面绘制问题，而是**主线程在播放中被大量无谓工作打扰**：
  1. 一个 `AppModel`（EnvironmentObject）里的 `progress` 每 0.1s 发布 → 所有读 `model` 的视图失效：671 行列表、整页设置、底栏都跟着重算（即使它们没用到进度），叠加底栏扫光 TimelineView 60Hz + 迷你碟片 60Hz 定时器 + 每次换行 `updateNowPlayingInfo`。
  2. **点设置**：`selectPage(.settings)` → `rebuildDisplay()` 仍然构建全量 671 首 plan（收藏匹配 + 分组 + 排序 + 搜索过滤），然后 `SettingsView.onAppear` → `refreshCacheStats()` 在**主线程**同步枚举 `meta` / `cover` / `audio` / `downloads` 上千文件，同时 SettingsView 用普通 `VStack` 一次性构建 8 张卡片。
  3. **上下滑列表**：缓存完成/trim 时又同步 `refreshCacheStats()`；每 2 分钟 sync 即使 `no upload needed` 也无条件 `rebuildDisplay()`；`progress` 10Hz 让列表持续重算。
  4. 同步网络请求慢（日志 14s）时是 `await` 挂起，本身不阻塞主线程；真正卡的是回包后的 merge / 无条件 rebuild & 同时发生的缓存统计 / 后台缓存写盘。

### 3.2 修复（2.2.3）

| 位置 | 改动 | 效果 |
|---|---|---|
| `AppModel+Player` timeObserver | 0.1s → **0.25s**（4Hz） | 扫光由 `SmoothKaraokeText` 的 TimelineView 帧级外推（≤0.85s），不再需要 10Hz 进度；换行/自动居中在播放页内 ≤0.25s，足够跟手 |
| `handleTick` | `progress` 发布按页面降频：**播放页 0.25s / 列表页 0.5s / 设置页 0.75s**；其他页面走 0.5s | 列表重算 10Hz → 2Hz；设置页 10Hz → 1.3Hz；底栏扫光仍由 TimelineView 外推，不断流 |
| `playbackSaveCounter` | 10 → **4**（×0.25s ≈ 1s） | 播放进度仍约 1s 落盘一次 |
| `pause()` | 暂停前读取 `AVPlayer.currentTime()` 更新 progress/currentLine | 非播放页降频不会让断点、锁屏歌词、进度条停在旧位置 |
| `startPlayback` | `lastProgressPublishAt = 0` | 新歌立即发布首帧进度 |
| `rebuildDisplay` | `page == .settings` 时**直接 return**（清空 visible 并跳过 plan / 收藏 / 搜索 / 活跃歌曲过滤） | 点设置不再白算 671 首 plan；离开设置时由 `selectPage` 正常重建 |
| `refreshCacheStats` | 改为 **Task.detached(utility) 后台枚举** + 回主线程、账号未切换才写入；新增 `AppPaths.fileStats(in:extensions:)`（支持 Task 取消）；取消上一任务，统计未变不重复发布 | 点设置 / 缓存完成 / 清缓存 / 回前台不再主线程扫上千文件 |
| `SettingsView` | 卡片容器 `VStack` → **`LazyVStack`** | 8 张卡片按需构建，打开设置 & 滚动更轻 |
| `syncNow` | 仅 `favoritesChanged || removedChanged || deletedChanged` 才 `rebuildDisplay()`；仅歌词/偏移变化只 `reloadCurrentLyricsFromStore()`；无变化什么都不做 | 每 2 分钟 `no upload needed` 的自动同步不再重建 671 首 plan |
| 2.2.1 已有 | `SpinningDisc` 只转封面图 / 阴影静止 / 60Hz 上限；歌词滚动去 mask、拖动暂停扫光；播放页覆盖时底层列表 / 底栏不移入视图树；`MiniDiscCover` 暂停不写 lastTick | 继续保留 |
| 2.2.2 已有 | `updateNowPlayingInfo` 只在换句 / 强制刷新时调用（不是 10Hz）；锁屏当前歌词；media type audio | 继续保留 |

### 3.3 仍保留 / 已审查但未改

- `trimAudioCache()` 仍在主线程枚举 audio 目录（通常只有个位数缓存文件，日志 14:47:15 的 trim 属小开销）并删除超限旧缓存；真正的大枚举（meta / cover 上千文件）已移后台。
- 播放页全屏时 0.25s tick（自动居中 / 歌词行）；退出播放页后降频。
- `refreshLocalMusic` 只在进本地音乐 / 回前台 localMusic 时扫 `Documents/本地音乐`（少量）；扫描云盘是异步分页，已边扫边出。
- 缓存下载 / trim 在后台写文件；缓存完成回调仍会触发 trim + 异步统计（不再主线程大扫）。
- 日志 / `/status` 无帧率埋点；无法从日志直接读 FPS；本轮结论来自日志事件时序 + 全路径代码审查 + 实际修复。
- 未改同步协议 / 未改 2.2.2 的 per-song、同步开关、锁屏歌词口径（同步以 PC 会话为基准）。

## 4. 模拟器 UI 走查（25 屏）

- Workflow：`.github/workflows/ui-snapshots.yml`；运行：**#50593451893** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50593451893
- 状态：**success**（25 张截图 + 7 个 debug 证据）；断言 `version=2.2.3`。
- 重点：`05-settings` / `16-settings-sync`（LazyVStack 下设置页仍完整、同步开关在）、`14-18` settingsAnchor 各屏（LazyVStack + ScrollViewReader 锚点正常）、`01-main` / `02-favorites`（左右滑 tab 后的 UI 与 2.2.2 一致）、`03-player` / `04-lyrics`（封面 / 歌词页无右上按钮）、`24-lyric-search`、`21-main-playing`（48pt 封面 + 细环）。
- `20-settings-debug` / 烟测：版本 2.2.3、songs、play、screenshot 通过。
- 25 张：`00-welcome`、`01-main`、`02-favorites`、`03-player`、`04-lyrics`、`05-settings`、`06-settings-light`、`07-drawer`、`08-light-player`、`09-support`、`10-downloaded`、`11-deleted`、`12-search`、`13-login`、`14-settings-library`、`15-settings-cache`、`16-settings-sync`、`17-settings-diagnostics`、`18-settings-about`、`19-scanning`、`20-settings-debug`、`21-main-playing`、`22-local-music`、`23-welcome-local`、`24-lyric-search`。

## 5. 真机复测清单（装 2.2.3 后）

1. `/status` 应 `version=2.2.3`, `build=43`；原有数据保留。
2. **首页左右滑**：云盘音乐 tab 左滑 → 我喜欢的；我喜欢的右滑 → 云盘音乐；纵向滚动仍正常；点击 tab / 搜索 / 长按 / 排序不变。
3. **左缘右滑返回**：封面页从左缘右滑 → 回首页；歌词页从左缘右滑 → 回封面页（再滑一次回首页）；顶部下滑 / 点空白 / 上滑进歌词 / 歌词行点句都不受影响；左上向下箭头仍在。
4. **点设置**：从列表点左上菜单 → 设置，应即时打开、不再卡一下；设置内上下滚动更顺；切回列表正常重建排序 / 收藏。若仍明显卡，请记录：在哪个入口点、是否正在播放 / 缓存中、是否打开严格日志（可看 `diag.log` 时序）。
5. **首页上下滑**：播放中上下滑列表、打开抽屉、切 tab 应更顺；底栏歌词扫光仍连续（0.5s 外推）；播放页内自动居中 / 扫光仍跟手（0.25s）。
6. **回归**：2.2.2 per-song 偏移 / 三端同步 / 同步提示开关 / 锁屏歌词 / media type；2.2.1 手势 / 封面旋转 / 歌词滚动 / 搜索卡片；2.2.0 本地音乐 / 导入 / 已下载 / 设备歌词 / 账号库；2.1.0 排序 / strict-id。
7. 异常：设置 → 诊断与日志；`/status`、`/logs`、`/screenshot.png`；对比 `cache done` / `sync` 的时间点与卡顿是否还重合。

## 6. 验证边界

- **已实测**：2.2.3 构建 success；36/36 单测；25 屏模拟器截图（version 2.2.3、设置页 LazyVStack / 锚点 / 同步开关）；在线调试烟测；真机 2.2.2 `/status` + `/logs` 读取；性能代码路径审查。
- **未实测（需真机）**：左右滑 tab 与左缘右滑返回的实际手势命中（模拟器无法自动触摸；无 XCUITest）；点击设置 / 上下滑是否达到“不卡”的体感（无 Xcode Instruments 帧率采集，日志无 FPS；本轮是基于真机日志事件时序 + 全路径热点的结构性修复）；缓存完成 / 同步与滚动同时发生时的并发表现；锁屏歌词 / 灵动岛（2.2.2 项，仍待真机）。
- 本轮性能修复未改数据模型 / 同步协议 / UI 结构；如果真机仍卡，可用真机日志（`/logs` + 卡顿时间点）继续定位（如缓存下载器写盘期间、或 sync 回包后的 merge 时刻）。
- 2.2.3 的 25 屏来自 run #50593451893；`24-lyric-search` 仍为固定演示结果；`13-login` 正常。
