# 验证记录 · 云盘音乐 iOS 2.3.1（误触播放修复 / 设置右滑返回 / 流畅度 / LX 搜索加速 / 撤捐赠）

- 日期：2026-12-20
- 仓库：https://github.com/favorite-s/cloudmusic-ios；测试分支 `lx-sources`（**未 tag、未 push main、未发布**）
- 版本：**2.3.1 (46)**；基于 2.3.0 测试分支（LX 用户源 + B 轻量刷新）继续迭代
- 2.3.0 的 LX / B 说明见 [`LX-SOURCES-2.3.0.md`](LX-SOURCES-2.3.0.md)、[`CLOUD-REFRESH-B-2.3.0.md`](CLOUD-REFRESH-B-2.3.0.md)；本轮不改同步 schema。

## 0. 用户新反馈（实测 2.3.0 测试包）

1. **主页左右滑动会判定播放音乐**。
2. **软件比较卡，不够流畅**。
3. **设置也不能右滑返回**。
4. **在线搜索很慢；去掉提示词，只显示聚合搜索**。
5. （PC 转达用户指令）**撤掉捐赠 / 打赏入口与收款码**，关于改为「免费工具 · 无广告 / 无会员 · 不接受捐赠与商业合作」。

## 1. 真机日志（2.3.0 build 45）

- `/status`：`page=library`, `songs=1140`, 正在播放；`cloudFolderRefresh.lastFiles=1135`, `lastReason=sync`, `lastAt` 紧跟 sync → B 轻量刷新在每次 sync 后 list `/云盘音乐` 的 **1135 个文件**。
- `/logs` 17:58–17:59：`player begin 解药 → 今年勇 → 走着走着就散了 …` 每隔几秒换一首，同时 `cache done`（20–30MB）+ `trim` + `lyric auto` + `sync` 连环触发 → 与“左右滑一下就开始播一首”一致；每次误播都带来歌词网络、缓存写盘、同步与重建，主观上更卡。
- 判断：**误触播放**是主因；**B 的 1135 文件 list 在 CloudClient(@MainActor) 里解码** 与 `progress` 发布是叠加的性能因素。

## 2. 修复

### 2.1 主页左右滑不再误触播放
- 原因：`LibraryPage` 的 `.simultaneousGesture(libraryTabSwipe)` 能识别横向拖动，但纵向 `ScrollView` 不会像拦截纵向滚动那样取消覆盖其上的 `Button`；横向滑动在行上结束时 Button 仍收到 tap-up → 播放。
- 修复：
  - `SongRow` 主点击从 `Button` 改为 `.contentShape(Rectangle()).onTapGesture { onPlay() }`（TapGesture 会因拖动失效）；
  - `LibraryPage` 增加 `horizontalSwipeActive`：`libraryTabSwipe.onChanged` 检测到 `|dx|>16 && |dx|>1.3|dy|` 立即置位；`play(_:)` guard 它；`onEnded` 后 0.35s 再复位（覆盖 Button 先/后收到 touch-up 的时序）；
  - 纵向滚动 / tab 点击 / 长按菜单 / 收藏 / 下载不受影响；左右滑切 tab 仍是同一 spring 动画。
- 真机验证：左右滑多个来回不再出现 `player begin`；只点行才播放。

### 2.2 设置 / 子页左缘右滑返回
- `SettingsView` 根 `.simultaneousGesture(settingsEdgeBack)`：`startLocation.x <= 36 && dx > 64 && |dx| > 1.4|dy|` → 与左上返回箭头一致 `selectPage(.library, tab:)`。
- `LibraryPage` 增加 `libraryEdgeBack`：最近播放 / 本地音乐 / 已下载 / 已删除（`page != .library`）左缘右滑 → 回云盘音乐（本机模式 → `exitLocalOnlyMode`）。
- 正在播放（封面 / 歌词页）2.2.3 已有的层级返回保留（歌词→封面→首页）。
- 不改左上返回按钮；不引入 NavigationStack；不与列表纵向滚动 / 歌词滚动冲突。

### 2.3 流畅度（2.3.0 真机反馈）
- **误触播放**（见 2.1）消除了“滑一下 → 起播 → 缓存 20–30MB + 抓歌词 + 同步”的连锁重活。
- **B 轻量刷新移出主线程**：CloudClient 是 `@MainActor`，原 1135 文件 / 12 页 JSON 解码全在主线程。新增 `CloudClient.lightSession` + `nonisolated lightListFolderPage / lightFindRootFolder / lightListFolderAllFiles`（同 URL / Cookie / 响应模型，独立 URLSession 在后台解码），`AppModel.refreshCloudFolderLight` 改用它。
- **B 只在云盘音乐首页可见时刷新**：`page == .library && !isPlayerPresented`（设置页 / 播放页 / 抽屉不刷新，回列表再触发）；`/云盘音乐` folderId 按账号内存缓存（不用每次重新找文件夹）；轻量触发 10s 节流；timer 20s / onResume / 打开云盘音乐 / 收藏同步后 / 扫描后触发保留；防重入、失败只日志、新增>0 提示、不删口径不变（B 口径未改）。
- **列表页 progress 发布降频**：原 0.5s（2Hz）→ **0.75s（1.33Hz）**；播放页仍 0.25s 跟手；底栏扫光由 TimelineView 外推（≤0.85s）仍连续；断点 / 暂停精确 currentTime 不变。
- 保留 2.2.3：tick 0.25s、缓存统计后台枚举、设置页跳过 buildPlan + LazyVStack、同步无显示变化不 rebuildDisplay、播放页覆盖时底层列表 / 底栏不驻留、封面只转图片 / 阴影静止、歌词去 mask / 拖动暂停扫光。
- 说明：仍无 FPS 埋点 / Instruments 采样；以上为日志时序 + 代码级热点修复，需真机体感确认。

### 2.4 在线搜索：并行 + 缓存 + 去提示词
- **搜索并行**（`OnlineLxRuntime.search`）：所有 search provider 用 `withTaskGroup` 并行；每 provider 本地按 key/signature 去重；全部返回后按 provider 顺序合并 / 全量去重 / 部分源失败逻辑不变（`succeededPlatforms` 保留同平台其它源成功则不报错）。
  - macOS 探针实测：搜索「晴天」**3165ms**（原 8589ms / App 内 9574ms；27 条 / 4 条部分失败不变）；App 内快照实测见 §3。
- **同关键词 90s 缓存 + 保留上次结果**：`AppModel.onlineLastSearchQuery / onlineLastSearchOutcome / onlineLastSearchAt`；`searchOnline` 同关键词 90s 内直接复用；`OnlineSearchView.onAppear` 恢复上次关键词 / 结果（关掉 sheet、试听后回来仍有结果，不重搜）；改源 / 关开关会清缓存。
- **去掉搜索页提示词**：移除空状态大段标题 / 说明 / “默认只有飞长道…” / 底部临时播放 / 上传说明 / “查看管理源”大按钮；搜索框 placeholder 改 `聚合搜索：歌名 / 歌手`；源摘要只留 `已启用 N/N 个 LX 用户源`；搜索中只显示 `聚合搜索中…`；无结果只显示图标 + “没有找到结果”；管理入口保留右上角「管理音源」。错误 / 部分源失败仍显示（必要信息）。
- 取链：iOS 总预算 **20s**、单次 `musicUrl` 调用 timeout ≤10s（原来是 22s / 无总预算，410 回退可能拖 40–80s）；**拒绝 ogg/opus 等 AVPlayer 不支持格式**继续回退（避免交付不可播地址）；Range 探测仍 200/206；content-type 定格式；qs 320k m4a / kw flac / 失败部分保留口径不变。
- 未做（PC 本轮新基线，iOS 后续按最终口径）：搜索建议联想、历史、大小显示、normalized name+size 去重、无损优先、搜索状态跨页面保持（iOS 已做搜索 sheet 内保留 / 缓存）。

### 2.5 撤掉捐赠 / 打赏入口与收款码（PC 转达用户指令）
- 删除：`SupportOverlay`（打赏弹窗 + 支付宝二维码）、`SupportQR` 图片资源（Assets + 打包）、设置 → 关于的「打赏作者 · 为爱发电」按钮、抽屉「打赏作者」入口、`isShowingSupport / openSupport / closeSupport`、`SupportOverlay` 根视图 / 动画、Demo `support` 屏、快照 `09-support`、`docs/screenshots/09-support.jpg`。
- 关于区：说明改为「云盘音乐是个人出于兴趣做的免费工具：无广告、无会员功能，不接受捐赠与商业合作。」+ 明确一行 `免费工具 · 无广告 / 无会员 · 不接受捐赠与商业合作`；保留隐私说明（登录会话 / 缓存只在本机等）。
- 保留导出诊断日志的 `ExportedLogView`（原在 Overlays.swift；已单独恢复，未误删）。
- App 包内不再有 SupportQR / 收款码；`rg 打赏|SupportOverlay|SupportQR` 源码只剩“已撤下”说明。README / 使用说明 / FEATURES 已同步清理；历史 2.2.x 验证文档作为版本历史保留（旧版曾存在，2.3.1 起无）。
- **不改同步 schema**；不发布。

## 3. 验证（2.3.1）

- 构建：**#50611196418**（commit `e34bffa`，分支 `lx-sources`）**success**，**38/38 单测通过**；IPA **2,347,666 字节** SHA-256 `dfd71b531d4b1f27c567dd9ef5e31454e39842945a9647cd8f39cd61baf348ac`；zip 2,336,724 字节 SHA-256 `6c8027681c2374bbe68370a40c48d1939c8e5ea16b22facca44b987f62d2fed1`（测试包，不发布）。
- 首轮 2.3.1 构建 #50610904379 失败 1 处：删 Overlays.swift 时把 `ExportedLogView` 一并删了 → 已恢复（只删 SupportOverlay）。
- 快照：**#50611201822**（commit `e34bffa`）**success** → **27 屏**（原 28 去掉 09-support）；3 张在线源屏；LX 烟测：
  - App 内 `/action/lx-search`「晴天」**27 条 / 2186ms**（2.3.0 时 9574ms；并行 + 缓存生效）；4 条部分源失败同前。
  - App 内 `/action/lx-test` **17/17 / 3205ms**；`/online/sources` 17 个、defaultsAreEmpty=true。
  - App 内 `/action/lx-play?index=3` **2200ms**：qs「晴天（杰伦）」320k m4a · HYW；`/status` current=`lx:lx-feichangdao:qs:7711446756395255843`、**isPlaying=true、error=""**（song id 双 lx 前缀 bug 已修为 track.key）。
  - `18-settings-about.png`：无打赏按钮；出现「免费工具 · 无广告 / 无会员 · 不接受捐赠与商业合作」+ 新说明；`07-drawer.png`：仅「设置」，无打赏；`27-online-search.png`：只有搜索框 + 源摘要，无提示词大段文案。
- 探针复测（run #50611196418）：17/17 连接；「晴天」**27 条 / 2844ms**（原 8589ms；并行生效）；kw 晴天在 410/522 上游失败下 20s 预算内报部分失败（22.1s，原无预算会拖到 48s+）；qs 320k m4a **2779ms 成功**。
- 需真机复测：主页左右滑不误触播放；设置 / 子页左缘右滑；整体流畅度（尤其列表滚动、设置、播放中）；在线搜索首屏速度；搜索页无提示词；关于 / 抽屉无打赏且无 SupportQR；试听仍正常（qs 320k m4a）；B 仍只增改不删。
- 未真机验证：iPhone 直连 raw GitHub / 加速镜像（前次 2.3.0 已实测 17/17 对 iPhone 有效？用户已搜到 27 条 → 说明真机 LX 网络可用）；B 真机云盘刷新；A 整理文件夹（未做）。

## 4. 文件

- `Sources/UI/MainScreen.swift`（SongRow TapGesture、horizontalSwipeActive、libraryEdgeBack、gift 行删除）
- `Sources/UI/SettingsView.swift`（settingsEdgeBack、关于免费说明、删打赏按钮）
- `Sources/AppModel+CloudRefresh.swift`、`Sources/CloudClient.swift`（非隔离 light listing、folderId 缓存、页面 / 节流 / 防重入）
- `Sources/OnlineLxRuntime.swift`（并行搜索、取链预算/格式过滤）、`Sources/AppModel+Online.swift`（搜索缓存）、`Sources/UI/OnlineViews.swift`（去提示词、恢复上次结果）
- `Sources/App.swift`、`Sources/AppModel.swift`、`Sources/UI/DemoSupport.swift`、`Assets.xcassets`、`docs`（撤捐赠）
- `.github/workflows/ui-snapshots.yml`（去 09-support、2.3.1 断言）
