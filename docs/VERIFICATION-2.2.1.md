# 验证记录 · 云盘音乐 iOS 2.2.1（手势 / 流畅度 / 歌词搜索 / 自动同步）

- 日期：2026-12-20（Asia/Shanghai）
- 仓库：https://github.com/favorite-s/cloudmusic-ios ；tag `v2.2.1`
- 代码提交：`6c5490a03a70174e416ee515edcb7d6cada2b0ac`（之后再改只有文档 / 截图）
- 版本：**2.2.1 (41)**；Bundle ID `com.yunpanyinyue.cloudmusic`；iOS 16.0+
- 上一版：2.2.0（本地音乐 / 导入 / 已下载 / 设备歌词 / 账号库 / 退出本地入口）见 [`VERIFICATION-2.2.0.md`](VERIFICATION-2.2.0.md)；2.1.0 手势 / 扫光 / 底栏 / id-first 收藏排序见 [`VERIFICATION-2.1.0.md`](VERIFICATION-2.1.0.md)。

## 0. 本次真机反馈（用户截图 + 原话）

1. 可以把右上角的封面和歌词按钮去掉。
2. 封面转动很卡。
3. 歌词点击空白页不能回到封面。
4. 歌词滚动会抖动卡，不是扫光卡。
5. 首页下面封面可以大一点点，那个封面进度描边可以细一点点。
6. 歌词搜索要像安卓那样卡片实时显示。
7. 还有关于自动同步的，也要进行修正（截图里歌词页顶部弹了「自动同步未生效：已取消」）。
8. 还要注意流畅度刷新率、页面切换动画，刚才就突然卡了。

## 1. 云构建

- 运行：**#50588526842** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50588526842
- 结果：**success**（build + tests + package）
- Artifact `CloudMusic-unsigned-ipa`（ID `17351180401`）：
  - `CloudMusic-2.2.1-unsigned.ipa`：**2,111,915 字节**
  - SHA-256：`def10026ce1a65ff482a0a4ceb5dbe3393f5a2c3dd646ed052948f15474b8ed0`
  - `CloudMusic-2.2.1-ipa.zip`：2,102,268 字节；SHA-256 `35844c61cfdde47e1735cfb6a8972a22ac36b0e11c29988d5ee9ef3eeb07dfcc`
- Artifact `CloudMusic-build-logs`（ID `17350169577`）：`ios-logic-tests.log` **35/35** 通过。
- `project.yml` / `AppModel`：2.2.1 / build 41；其余 Info.plist 配置未变。
- 2.2.1 期间两次构建（`419113e`、`6c5490a`）均 success。

## 2. 代码改动 & 根因

### 2.1 移除右上角「封面 / 歌词」切换按钮
- `NowPlayingView.topBar` 删除右上 `Button`（Capsule 图标 + 文案）；仅保留左上向下退出 + 居中「正在播放 / 歌名」。
- 切换仍靠：封面页点上半区 / 上滑进歌词；歌词页点空白 / 顶部区域下滑回封面；点歌词文字跳句。
- 同步更新 README / 使用说明 / FEATURES 的旧描述。

### 2.2 歌词点空白回封面（根因 + 修复）
- **根因**：`LyricRowView` 在文字 Group 外有 `.frame(maxWidth: .infinity)` 后再 `.contentShape(Rectangle())`，父层又给整行挂 `.highPriorityGesture` → 每行命中区 = 整行宽度（含左右留白）。用户截图红圈正是两侧留白；点那里实际触发了「点句 seek」，不会 close。
- 修复：
  - `LyricRowView` 新增 `onTap`；Tap 只挂在**文字 Group**上：先 `.contentShape(Rectangle())`，再 `.highPriorityGesture`，**之后**才 `.frame(maxWidth: .infinity)`；外层不再 `contentShape` / 不再挂整行手势。
  - `lyricsScroll`：在 VStack 内容加透明背景 `Color.clear.contentShape(Rectangle()).onTapGesture { closeLyricsPage() }`（覆盖行间 / 两侧 / 上下留白）；ScrollView 的 `.onTapGesture` 仍保留；行内文字高优先级手势阻止父级 close。
  - 顶部下滑回封面条件保留（`startY < 290`，垂直主导 > 36）。

### 2.3 封面转动不卡
- **旧实现**：`SpinningDisc` 用 60Hz `Timer` + `@State angle`，且 `.rotationEffect` 套在包含 `.shadow(radius:30,y:18)` 与 `blur(radius:26)` 阴影的整体 ZStack 上 → 每帧对带动态阴影的合成层做离屏重算，真机卡。
- 新实现：
  - `TimelineView(.animation(minimumInterval: 1/60, paused: !isPlaying))` 纯时间驱动角度（`baseAngle + elapsed*18°/s`）；`onChange(isPlaying)` 在暂停时捕获当前角、恢复时重设 anchor → 暂停停住、恢复续转，无 60Hz Timer / @State。
  - **只对封面 Image 做 `rotationEffect`**；圆环 / 高光 / 模糊阴影全部静止在 TimelineView 外；**移除**外层动态 `.shadow`（立体感由静止的模糊黑圆提供）。
  - 60Hz 上限（旧 `.animation` 未设 minimumInterval，在 ProMotion 上可能跑 120Hz）。
- 其他：正在播放页覆盖时，`LoggedInRoot` / `LocalOnlyRoot` 不再把 `LibraryPage` / `PlayerBar` 留在视图树里（避免 1137 行列表 + 底栏扫光 + 迷你碟片在背后跟 0.1s `progress` 一起刷新）；`NowPlayingView` 进入过渡由 scale+opacity 改纯 `.opacity`。
- `MiniDiscCover` 暂停时不再写 `lastTick`（旧代码每帧写 @State 导致 60Hz 空转重绘）。

### 2.4 歌词滚动抖动卡（不是扫光）
- 移除 `ScrollView` 上的渐变 `.mask`（高开销离屏合成）。
- 新增 `@State isUserScrolling`：由 `lyricsPage` 的 `simultaneousGesture(DragGesture(minimumDistance:12, coordinateSpace:.global))` 的 `onChanged/onEnded` 维护；拖动时：
  - 当前行 `SmoothKaraokeText` 的 `isPlaying` 传 `model.isPlaying && !isUserScrolling` → TimelineView 暂停，扫光冻结、松手后 reanchor；
  - `onChange(currentLine)` 不触发自动居中（`if !isUserScrolling`），不跟用户手势打架。
- `SmoothKaraokeText` TimelineView 上限 60Hz（`minimumInterval: 1/60`）。
- 自动滚动仍为 0.34s easeInOut，只在 `currentLine` 变化时触发；重复的 onAppear 定位保留。

### 2.5 底栏封面大一点 / 进度描边细一点
- `PlayerBar`：`MiniDiscCover` 42→**48pt**。
- `MiniDiscCover`：进度描边 `stroke = max(1.4, side * 0.03)`（原 `max(2.5, side * 0.055)`，42pt 时 2.5 → 48pt 时约 1.44）；轨道与进度同细；内圈封面随之外径略大（outer/disc 计算沿用）。
- 布局：底栏 HStack 仍自适应，文字区略窄；已用模拟器 `21-main-playing` 截图确认未溢出。

### 2.6 歌词搜索改 Android 式大卡片实时显示
- `LyricSearchView` 完全重写（保留 `LyricEditorView`，加 `onSaved` 回调）：
  - 顶部「歌曲」「歌手」两行（`titleQuery` / `artistQuery`，初始由歌名 / 歌手填入）+ 右侧「搜索」；`searchSeq` 防旧请求回填；真实搜索仍 `LyricProviders.searchAll`。
  - 结果：`TabView(selection:$page)` + `.tabViewStyle(.page(indexDisplayMode:.never))` 左右滑；上方 `1/N` + 「左右滑动 · 实时高亮」+「按时长接近度排序」。
  - `LyricPreviewCard`：来源 badge + 标题 + `✓ 时长吻合 / 差 Ns / 仅预览`；歌手 + 结尾时间；大歌词区 `ScrollViewReader` + `TimelineView(.periodic(0.5s))`，用 `LyricsLogic.index(at: progress + offset)` 实时高亮当前播放行（`C.accent` + 加粗）、`scrollTo(newAt, anchor:.center)` 自动居中；未播放该歌时 `isCurrentTarget=false` 仅预览不高亮。
  - 底部固定：等宽「使用」（主题渐变）/「修改」（surface）+ 小按钮「没有满意的，我要求歌词」。
    - 使用：`useChosenLyric` → 云盘歌写账号 / 已下载 / 导入写设备层（与 2.2.0 规则一致）→ dismiss + 成功触感。
    - 修改：带当前选中卡片歌词进编辑器（无结果时带设备 / 账号已有歌词）；保存后 `onSaved` 连同搜索页一起关闭。
    - 我要求歌词：优先带设备 chosen/auto → 账号 chosen → 缓存；没有再空白编辑器。
  - 非当前歌曲（从本地音乐行点歌词 badge）：`仅预览`，也可使用 / 修改，写入设备层。
- Demo：`DemoSupport.lyricSearchDemoResults`（LRCLIB / 网易云 / QQ音乐，结尾 267 / 252 / 241；第一张与目标 267 吻合），`-uiScreen lyricsearch -uiLyricDemo` 弹出 sheet，`24-lyric-search` 截图；不联网、可重复。真实进度 78s → 当前行「星光在长长的河里游」高亮并自动居中。

### 2.7 自动同步「已取消」修正
- **根因**：
  - `syncNow` 运行在 `syncDebounceTask`（或 `syncRetryTask`）里；`markSyncDirtyAndSchedule()` 无条件 `syncRetryTask?.cancel()`，`scheduleSync()` 无条件 `syncDebounceTask?.cancel()`。
  - 于是同步进行中用户改歌词 / 收藏 / 偏移 → 正在 `await` 网络请求的 `syncNow` 被 cancel → `URLError.cancelled` → catch：写 `lastError="已取消"`、`lastSyncAt`、弹「自动同步未生效：已取消」、`scheduleSyncRetry()`。用户截图正是这条 Toast。
  - `requestManualSync()` 也先 cancel retry 再判 `syncIsRunning`，手动点同步也可能 cancel 在途 retry 同步。
- **修复**：
  - `scheduleSync(delay:)`：先 `if syncIsRunning { syncAgain = true; return }`，不再 cancel 任何任务；只有非运行态才 cancel 旧 debounce / retry 并新建 debounce。
  - `markSyncDirtyAndSchedule()`：只在 `!syncIsRunning` 时 cancel retry；运行中只写 dirty / changedAt，由 `scheduleSync` 置 `syncAgain`，defer 统一排下一轮（0.3s）。
  - `requestManualSync()`：先判 `syncIsRunning` → 排队 + Toast 提示；非运行态才 cancel 挂起的 retry/debounce 并启动 manual。
  - `syncNow`：运行中守卫已有；`syncAgain` 完成后由 defer 重新调度；下载后 `changedAt` 变化的“本轮放弃稍后重来”逻辑保留。
  - 新增 `isSyncCancellation(_:)`（`CancellationError` / `URLError.cancelled` / `NSURLErrorCancelled` / 文案含 cancelled）；catch 中若为取消：
    - 不写 `lastError`、不动 `lastSyncAt`、不弹错误 Toast、不当作普通失败；
    - 仅当 `!manual` 且仍有 dirty / new changedAt 时走既有 15/45/120s 退避重试（`scheduleSyncRetry()`）。
  - 换号 / 登出 / `gen != syncGeneration` 的取消本来就在 catch 前 `return`；不误报。
- 预期：在同步中连续修改歌词 / 收藏 / 偏移 → 不再出现「已取消」Toast；`/status.sync.lastError` 不再被 `已取消` 污染；改动会在本轮结束后 0.3s 被合并上传；成功 Toast 正常。
- 备注：旧版本已写入 `lastError="已取消"` 的本地状态，升级后首次成功同步会清空（`lastError=""`）；更新后首次启动一般立即 scheduleSync。

### 2.8 其他小项
- `SmoothKaraokeText` 60Hz 上限；`NowPlayingView` 隐藏底层；`DemoSupport` lyricsearch；`ui-snapshots.yml` 加 `24-lyric-search`、版本断言 2.2.1。
- 2.2.0 的本地音乐 / 导入 / 已下载 / 设备歌词 / 账号库 / 退出本地入口 / strict-id 排序全部保留。

## 3. 模拟器 UI 走查（25 屏）

- Workflow：`.github/workflows/ui-snapshots.yml`；运行：**#50588714644** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50588714644
- 状态：**success**（25 张截图 + 7 个 debug 证据）；新增 `24-lyric-search`（Android 式卡片实时高亮；演示结果 3 张，1/3）；`03-player` / `04-lyrics` 右上角按钮已消失；`21-main-playing` 底栏封面 48 / 细环；`07-drawer` 等保持。
- 25 张：`00-welcome`、`01-main`、`02-favorites`、`03-player`、`04-lyrics`、`05-settings`、`06-settings-light`、`07-drawer`、`08-light-player`、`09-support`、`10-downloaded`、`11-deleted`、`12-search`、`13-login`、`14-settings-library`、`15-settings-cache`、`16-settings-sync`、`17-settings-diagnostics`、`18-settings-about`、`19-scanning`、`20-settings-debug`、`21-main-playing`、`22-local-music`、`23-welcome-local`、`24-lyric-search`。
- 烟测：`/status` 断言 `version=2.2.1`；`/songs`、`POST /action/play`、`/screenshot.png` 通过（App 停在 `24-lyric-search` sheet）。
- 截图说明：本轮 `13-login` 加载正常（433 KB）；`24-lyric-search` 使用固定演示结果（不联网），实时高亮仍读取真实 `progress=78`（高亮「星光在长长的河里游」并自动居中）。`03-player` / `04-lyrics` 已确认右上角按钮消失；`21-main-playing` 底栏封面 48pt、进度环明显变细且未溢出。

## 4. 真机复测清单（装 2.2.1 后）

1. 覆盖安装 `CloudMusic-2.2.1-unsigned.ipa`；`/status` 应 `version=2.2.1`, `build=41`；原有数据保留（2.2.0 的下载 / 导入 / 设备歌词 / 账号库）。
2. **右上按钮**：封面页与歌词页都不再有「封面 / 歌词」胶囊；点封面页上半区 / 上滑仍进歌词；歌词页点歌词文字跳句；点空白（两侧留白 / 上下空白）回封面；顶部区域下滑回封面；中间下滑只滚歌词；左上向下退出。
3. **封面旋转**：点播后看大碟片是否匀速顺滑；暂停应停住、恢复从原角度续转；封面页 ↔ 歌词页来回、打开播放页瞬间不应突然卡住。
4. **歌词滚动**：单指拖动歌词应跟手；拖动时当前行扫光可暂停（松手恢复）、自动居中不抢手势；松手后滚动顺滑；当前句变化时自动居中不抖；扫光仍连续。
5. **底栏**：首页 / 本地音乐等底部播放条的圆形封面比之前大一点（48pt）、外圈进度环更细；暂停时无空转。
6. **歌词搜索**：播放页点「换歌词」→ 歌曲 / 歌手两行 → 搜索 → 1/N 大卡片左右滑；卡片内当前播放行实时高亮并自动滚到中间（播放中）；「使用」生效；「修改」带当前卡片歌词进编辑器；「没有满意的，我要求歌词」可空白编辑；从本地音乐行点「歌词 / 配歌词」打开时能预览 / 修改并写设备层。
7. **自动同步**：播放 / 改歌词 / 切歌同时快速点爱心、调偏移、换歌词（或等自动同步中操作），确认**不再弹**「自动同步未生效：已取消」；`/status.sync.lastError` 为空；日志出现 `cancelled (ignored, not a failure)` 属正常（不弹错）；更改最终被上传（`upload ok` / `no upload needed`）；手动同步在自动同步进行中只提示排队。
8. 回归：2.2.0 的本地音乐（下载 + 导入 + 设备歌词）/ 已下载管理 / 退出换号本地入口 / 最近播放 / 账号库；2.1.0 手势 / 扫光 / 底栏 / 我的喜欢顺序 / strict-id；2.0.2 ATS。
9. 异常：设置 → 诊断与日志；在线调试 `/status`、`/logs`、`/screenshot.png`。

## 5. 验证边界

- **已实测**：2.2.1 构建 success；35/35 单测；25 屏模拟器截图（`24-lyric-search`、`03-player` 无按钮、`21-main-playing` 48pt 封面 / 细环、`04-lyrics`）；在线调试烟测；代码层面对同步取消路径的静态审查与日志语义。
- **未实测（需真机）**：触摸空白关闭 / 行内 seek 的命中区手感；封面旋转帧率 / 歌词滚动手感（静态截图无法测量）；真机自动同步并发下的「已取消」是否彻底消失（需 `/status.sync` 与 `/logs` 观察）；真实歌词搜索结果卡片的实时高亮（截图用固定演示结果，真实搜索逻辑未改）。窗口/系统版本差异（ProMotion 120Hz vs 60Hz）以 60Hz 上限运行。
- 云同步仍是既有 merge-first v2；取消修复不改协议 / 不改共享 JSON。
- 若真机仍有滚动抖动，优先看是否自动滚动与手势叠加（当前拖动期间已禁自动居中），以及设备性能（已 60Hz 上限、去 mask、去动态阴影、隐藏底层列表）。

## 6. 对拍 / 协作

- 2.2.0 最终口径（本地音乐 = 下载 + 导入 + 设备歌词；已下载 = 下载管理 / 文件；云盘库按账号；我喜欢的 / 已删除跟账号；最近播放设备级；下载歌词设备层 canonical + 镜像同步）继续有效；PC 已将 2.2.0 对齐（其 92 单测 / UI 探针全过），Android 也按同一口径进行中；iOS 本轮只在此之上修反馈，不改归属。
- 用户新增反馈「电脑版只供参考，iOS 版功能和安卓差不多即可」：本轮歌词搜索按 Android 卡片实时显示实现；不额外追 PC 管理功能。
