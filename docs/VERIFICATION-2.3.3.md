# 验证记录 · 云盘音乐 iOS 2.3.3（设置返回卡顿 / 设置滚动掉帧 / 列表进一步减负）

- 日期：2026-12-20
- 仓库：https://github.com/favorite-s/cloudmusic-ios；测试分支 `lx-sources`（**未 tag、未 push main、未发布**）
- 版本：**2.3.3 (48)**；不改同步 schema
- 前序：2.3.2 对齐 Android ViewPager2（预建双页 + 原生分页 / 设置打开去隐式动画 + 不挂 PlayerBar / 免费声明定稿）；2.3.0 LX + B；2.3.1 误触/右滑/搜索并行/去提示词。
- 上一版验证：[`VERIFICATION-2.3.2.md`](VERIFICATION-2.3.2.md)

## 0. 用户反馈（2.3.2 真机）

1. **点开设置页再点左上返回按钮会卡顿，是很卡**。
2. **设置页上下滑动跟掉帧一样**。
3. **主页左右滑动比之前流畅，但还不够，还要更流畅**。
4. 2.3.2 真机在线日志：`/status` version=2.3.2 build=47、playing；`cloudFolderRefresh lastFiles=1136, lastReason=timer`；`[cloudRefresh] reason=account files=1136 added=1 updated=0 total=1141` → B 轻量刷新已真机工作（只增改不删）；播放中仍有 `cache done` + `trim`、`sync` 等背景事件。

## 1. 根因

### 1.1 设置返回“很卡”
- 进设置时 `selectPage(.settings)` 前半段做了跳过（rebuildDisplay 早返回），**但返回时 `selectPage(.library)` 无条件 `rebuildDisplay()`**：
  - `activeSongs = songs.filter` 1141 首；`favorites.contains(where:)` 33×1141 收藏匹配；`LibraryOrganizer.buildPlan`（排序/同名分组）+ favorites 排序；再为「云盘音乐 / 我喜欢的」**两份列表**做搜索过滤；重建 `LibraryPage` + 双页 `TabView`；`locateCurrentIfPossible`。
  - 这些全在主线程一次做完 → 点左上返回（或左缘右滑返回）明显卡顿。
- 而进设置期间通常没有改任何影响列表的数据。

### 1.2 设置页滚动掉帧
- 设置页虽不挂 PlayerBar，但仍被 `AppModel` 这个单一 `EnvironmentObject` 每秒一次的 `progress` @Published 更新（2.3.2 实际设置 1.0s）**整体重算**；`SettingsView` 里 10 张卡片 / 多个长 hint 文本 / 开关 Binding 都在这 1Hz 失效里重新求值。滚动时每秒一次整页重算 → 主观上持续掉帧。
- 2.3.2 已去掉 drawer 大列表动画 / PlayerBar；剩下的主要热源就是 progress 发布。
- 列表页 0.75s 的 progress 发布 + 双页 TabView（两页都在）会让 `LibraryPage` 以 1.33Hz 重算两页 ForEach；也是“还不够流畅”的剩余来源之一。

## 2. 2.3.3 修复

### 2.1 设置返回：复用缓存 + dirty 标记（未改显示数据不 rebuild）
- 新增 `displayDirtyWhileSettings`（`AppModel`）：
  - `rebuildDisplay()` 在 `page == .settings` 时早返回并**置 dirty=true**（设置页期间发生排序/合并设置变化、sync 收藏/删除变化、扫描结果等都会调用它）；正常 rebuild 结束置 false。
  - `searchText.didSet`：`page == .settings` 时不 rebuild；若进入设置时清掉非空搜索词，`selectPage` 手动置 dirty=true。
  - `selectPage(.settings)`：不再调用 `rebuildDisplay`（之前只是早返回）；保留 `plan` / 双页缓存。
  - `selectPage(.library)`：`wasSettings && !displayDirtyWhileSettings` → **`applyLibraryTabSelection()`（只换 visible 引用）+ `locateCurrentIfPossible()`**，不 `rebuildDisplay`；dirty 才走原重建。进设置时若改过排序/合并/收藏/搜索词则仍正确重建。
  - 设置 → 其它页（下载/删除/本地等）行为不变（rebuild）。
- 左上返回、左缘右滑返回、返回后再切 tab 都走轻量路径；无 B 触发重复（`scheduleCloudFolderRefresh("open")` 仍 0.3s debounce、后台、仅首页）。
- 缓存保持：进设置不清理 `libraryLocalSongs` / `libraryFavoriteSongs` / subtitles；返回时 TabView 直接用它们。

### 2.2 设置页滚动：前台不发布 progress
- `handleTick`：`settingsForeground = page == .settings && appIsActive` 时**完全跳过 progress 发布 / updateCurrentLine**（设置页在前台时不会每秒让 SettingsView 重算；设置页已无 PlayerBar，无需进度驱动）。
- 设置页退后台 / 锁屏：`appIsActive=false` → 恢复 **0.25s** 发布，锁屏歌词 / 断点照常；离开设置第一 tick 恢复进度发布（≤0.75s/1.0s 视页面）。
- 保留：设置页不挂 PlayerBar、LazyVStack、缓存统计后台枚举、打开设置无隐式大列表动画。
- 说明：设置页前台期间锁屏尚未可见；若在设置页锁屏，appIsActive 变 false 后立即恢复更新。

### 2.3 主页还要更顺：列表进度 1.0s + 扫光外推 1.15s
- `handleTick` 列表发布 0.75s → **1.0s**（两页 TabView 的 ForEach 总重算频率下降 25%；播放页仍 0.25s 跟手）。
- `SmoothKaraokeText` 外推上限 0.85s → **1.15s**：1.0s tick 下底栏扫光仍连续（下次 tick 重新锚定；播放页 0.25s 时外推只在 0.25s 内）。
- 保留 2.3.2：预建双页 + 原生 TabView(.page)（切 tab / 滑动不 rebuild、不 buildPlan、无 spring 大列表动画）、不误触播放。
- 仍无 FPS 埋点 / Instruments：本轮是依据“返回路径全量 rebuild + 设置页 1Hz 整页重算”两个确定热点做的结构性修复；真机体感需复测。若设置滚动仍掉帧，下一步将：对 SettingsView 的卡片做 Equatable/拆分观察、减少大段 hint 文本布局、或加 CADisplayLink 采样定位。

## 3. 验证（2.3.3）

- 构建：**#50615779835**（commit `b90efc8`，分支 `lx-sources`）**success**，**38/38 单测**；IPA **2,368,388 字节** SHA-256 `4d0c83606180059cf61ed23a27840333753a83cedbce0672b430f3b7f978fb63`；zip 2,356,334 字节 SHA-256 `b34f750701e3453e47cc4dc3407cbe4354671ea99b82dee986f40cab55400f48`（测试包，不发布）。
- 快照：**#50615784805**（commit `b90efc8`）**success**，**27 屏**；`05-settings.png` / `18-settings-about.png` 显示 v2.3.3 (48)；27 屏其余与 2.3.2 相同；LX 烟测：17/17、搜索 27 条 3533ms、qs 320k m4a 试听 1910ms `isPlaying=true`、`error=""`。
- 需真机复测：
  1. 主页 → 设置 → 左上返回：应即时回列表（不再 buildPlan）；设置里改了排序/合并/收藏/搜索后再返回仍正确重建。
  2. 设置页上下快速滑动（播放中）：应明显更顺（progress 不再每秒重算整页）。
  3. 主页左右滑：原生分页跟手；列表 progress 1.0s，底栏扫光仍连续（外推 1.15s）。
  4. 锁屏 → 回设置：歌词/断点不丢；离开设置恢复进度。
  5. 回归 LX 17/17 + 搜索 27 + qs 320k m4a；B `/云盘音乐` 只增改不删。
- 未做：A 整理文件夹、上传/上传查重；PC 评论/流式/倍速/可视化/四源打分等未跟进；不发布。

## 4. 文件

- `Sources/AppModel.swift`：`displayDirtyWhileSettings`、`searchText.didSet`、`rebuildDisplay` dirty、`selectPage` 设置返回快路径。
- `Sources/AppModel+Player.swift`：设置前台跳过 progress 发布；列表 1.0s / 后台设置 0.25s / 播放页 0.25s。
- `Sources/UI/SmoothKaraokeText.swift`：外推 cap 1.15s。
- （2.3.2 已有）`Sources/UI/MainScreen.swift` TabView 双页；`SettingsView` 无 PlayerBar；drawer 显式动画。
