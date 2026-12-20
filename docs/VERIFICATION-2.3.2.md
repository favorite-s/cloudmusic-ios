# 验证记录 · 云盘音乐 iOS 2.3.2（对齐 Android ViewPager2 的分页 / 设置打开流畅 / 最终免费声明）

- 日期：2026-12-20
- 仓库：https://github.com/favorite-s/cloudmusic-ios；测试分支 `lx-sources`（**未 tag、未 push main、未发布**）
- 版本：**2.3.2 (47)**；不改同步 schema
- 2.3.0：LX 用户源 + B 轻量刷新（`LX-SOURCES-2.3.0.md` / `CLOUD-REFRESH-B-2.3.0.md`）；2.3.1：误触播放 / 设置返回 / 搜索并行 / 去提示词 / 撤旧支持入口（`VERIFICATION-2.3.1.md`）。

## 0. 用户反馈（2.3.1 真机）

1. **依旧左右滑动卡顿**；让看 Android 怎么实现。
2. **打开设置也卡顿**。
3. （PC 转达最终定稿）免费声明改成「**免费工具 · 无广告 / 无会员 · 不接受商业合作**」；全包不再含“捐赠/打赏/收款”等字样（历史验证文档可留）。

## 1. 对照 Android 实现

- `cloudmusic-grok/.../MainActivity.java`：
  - 主页用 **`androidx.viewpager2.widget.ViewPager2`**（HORIZONTAL、`setUserInputEnabled(true)`、**`setOffscreenPageLimit(1)`**），`PagesAdapter` 里两页各自是现成的 `adapterLocal` / `adapterFav`（数据 `shownLocal` / `shownFav` 预先维护），页面切换由系统原生跟手滑动；`PageTransformer` 只做轻量 alpha/scale（1−0.28·|pos|）。
  - `onPageSelected` 只更新 `tabIndex` / `favOnly` / `shown` 引用、tab 样式、搜索提示、定位、`index==0` 时轻量拉 `/云盘音乐`、预取相邻歌；**不重建整份列表 / 不重排 / 不做大列表动画**。
  - 设置是独立的 **`SettingsActivity`**（新 Activity），没有 PlayerBar / 60fps 动画，主列表不参与设置切换过渡。
- 反观 iOS 2.3.1：
  - 主页是**自定义 `DragGesture`**（`onChanged` 置 `horizontalSwipeActive`、`onEnded` 才切），**不是原生跟手分页**；切 tab 时 `setLibraryTab` 调 `rebuildDisplay()`（`buildPlan` + 收藏匹配/排序/合并 + 全部过滤）再 `visibleSongs` 换整份 1000+ 行列表，并且外层 `withAnimation(.spring)` 把这次大列表替换也做了 spring 动画 → 每次滑完明显顿一下。
  - 打开设置：`LoggedInRoot` 有 `.animation(.spring, value: isDrawerOpen)`；从抽屉点设置时，抽屉关闭与 `LibraryPage → SettingsView` 切换在**同一个隐式动画事务**里（大列表被动画参与布局）；且设置页仍挂 `PlayerBar`（60fps 扫光 TimelineView + 迷你碟片 timer）并持续收到 progress（当时实际 0.5s / 2Hz 发布；2.3.1 文档写的 0.75 未真正落到代码，本轮已改）。
- 另外：2.3.1 的 `onChanged` 状态更新让整页在拖动中重算一次；`withAnimation + rebuildDisplay` 是“滑完卡”的主因。

## 2. 2.3.2 修复

### 2.1 主页：预建双页 + 原生分页（等价 ViewPager2）
- `AppModel.rebuildDisplay()`：页面为 `.library` 时**一次算出两个 tab 的列表**（`libraryLocalSongs` / `libraryFavoriteSongs` + 对应 total / subtitle；搜索词同时过滤两边），`visibleSongs` 取当前 tab；然后直接返回（不再在切换时重算 plan）。
- `AppModel.setLibraryTab`：若已在 `.library`，**只换 visible 引用**（`applyLibraryTabSelection`），不再 `rebuildDisplay()`；`locateCurrentIfPossible` 保留；`scheduleCloudFolderRefresh("tab")` 保留。
- `LibraryPage`：`云盘音乐 / 我喜欢的` 内容改为 **`TabView(selection:).tabViewStyle(.page(indexDisplayMode: .never))`**，两页各是 `libraryTabPage(tab:songs:subtitle:total)`（各自 `statusRow` + `ScrollView/LazyVStack`）；`TabView` 的 binding setter 只调轻量 `setLibraryTab`。跟手滑动 / 翻页由系统 UIPageViewController 负责（与 Android ViewPager2 同思路；offscreen 相邻页保留、滚动位置各自保留）。
- **删除自定义 `libraryTabSwipe` & `horizontalSwipeActive` & 滑完 spring 动画**；`setLibraryTab` 不再 `rebuildDisplay`；tab 按钮仍带 matchedGeometry 胶囊与轻量 spring（现在只是原生的页面切换）。
- `SongRow` 保持 `onTapGesture`（原生分页拖动会取消 tap，不会误触播放）。
- 搜索 / 收藏 / 删除 / 定位 / 播放队列按本页 `songs` 传入：`play(song, in: songs)`、`scrollToLocated(..., songs:)`、`listFooter(total:)`、`emptyView(tab:)`；`visibleSongs` 仍与当前 tab 一致供 `/songs` / 状态条 / 队列使用。
- 手工 `libraryEdgeBack` 仅对非 library 子页生效；不干扰分页手势。

### 2.2 打开设置：去掉大列表过渡动画 + 设置页不挂 PlayerBar
- `AppModel.openDrawer()` / `closeDrawer()` 各自用 `withAnimation`；**删除 `LoggedInRoot` 的 `.animation(..., value: isDrawerOpen)` 隐式动画**。从抽屉点设置时 `selectPage` 直接 `isDrawerOpen=false` + 换页 → 抽屉即关、设置页即开（无 spring 大列表过渡；与 Android 新 Activity 的即时切换同思路）。点遮罩 / X 的 `closeDrawer()` 仍带 0.2s 动画。
- **设置页不挂 `PlayerBar`**（`LoggedInRoot`: `currentSong != nil && page != .settings`）→ 去掉设置页上的 60fps 扫光 TimelineView、迷你碟片 timer 与对应重算（对齐 Android SettingsActivity 无底栏）。
- 进度发布：**列表 0.75s（1.33Hz，2.3.1 文档承诺但代码仍是 0.5，本轮真正改为 0.75）；设置 1.0s（不挂底栏，锁屏歌词最多 1s 延迟）；播放页仍 0.25s**；`SmoothKaraokeText` 外推 ≤0.85s 仍连续。
- 保留：设置跳过 rebuildDisplay / 缓存统计后台 / LazyVStack；B 轻量刷新后台化 + folderId 缓存 + 仅首页 + 10s 节流；2.2.3 的其余优化。
- 说明：仍无 FPS 埋点 / Instruments；本轮是照 Android 架构做的结构性改动 + 真机复测。

### 2.3 最终免费声明 + 全包清词
- 关于区 / hint / README / 使用说明统一改为：**「免费工具 · 无广告 / 无会员 · 不接受商业合作」**；不再出现“捐赠”字样。
- App 源码中已无 `捐赠 / 打赏 / 收款 / 为爱发电 / SupportQR / SupportOverlay`（仅历史验证文档留痕）；对 2.3.2 IPA 全包扫描（zip 内所有文件 UTF-8 / UTF-16LE）：旧词 0 命中；新声明「免费工具」「不接受商业合作」命中 `CloudMusic` 二进制；SupportQR 资源不存在。
- 2.3.1 已删打赏弹窗 / 抽屉入口 / 设置按钮 / 收款码；本轮只定稿文案 + 清词。

## 3. 验证（2.3.2）

- 构建：**#50613165600**（commit `0eabfd5`，分支 `lx-sources`）**success**，**38/38 单测**；IPA **2,367,988 字节** SHA-256 `19b76a2fe50d1bccde5da31474ac9e96fc7fa8effccbb01c47d292a8e7e4aee8`；zip 2,357,037 字节 SHA-256 `cc48e72c68cc6d5b9fed143c217646b48f496e6f44aa9fca69b5ade70f61bbe4`（测试包，不发布）。
- IPA 全包词扫描：`捐赠 0 / 打赏 0 / 收款 0 / 为爱发电 0`；`免费工具 1 / 不接受商业合作 1`（CloudMusic 主二进制）。
- 快照：**#50613170724**（commit `0eabfd5`）**success**，**27 屏**；`01-main.png` / `02-favorites.png` 验证预建双页 + 原生分页（各自状态条、收藏页同步按钮、无分页圆点、无重复 tabs）；`18-settings-about.png` 显示 v2.3.2 (47) 与新免费声明「免费工具 · 无广告 / 无会员 · 不接受商业合作」；`07-drawer.png` 仅设置无旧入口；`27-online-search.png` 保持无提示词。
- 快照 LX 烟测：17/17 连接 **2211ms**；搜索「晴天」**27 条 / 2199ms**（4 条部分失败）；试听 qs「晴天（杰伦）」**320k m4a / 3264ms**、`isPlaying=true`、`error=""`、current=`lx:lx-feichangdao:qs:7711446756395255843`。
- 需真机复测：主页左右滑是否跟手不卡、不误触播放（原生分页）；设置从抽屉打开是否不再卡 + 左缘右滑返回；列表滚动 / 播放中切 tab；`favorites` 页搜索 / 删除 / 定位；关于文案；LX 17/17、搜索 27 条、试听 qs 320k m4a；B 只增改不删。
- 未做：上传云盘、上传前查重、A 整理文件夹（等 Android 最终规则）；PC 评论 / 在线流式 / 倍速 / 可视化 / 四源打分等未跟进（本轮仅 PC，后续按口径）。

## 4. 文件

- `Sources/AppModel.swift`：`LibraryTab: Hashable`、双 tab 预建缓存、`rebuildDisplay` library 早返回、`setLibraryTab` 轻量换引用、`openDrawer/closeDrawer` 显式动画。
- `Sources/UI/MainScreen.swift`：`libraryPager`（TabView.page）、`libraryTabPage`、`statusRow(tab:subtitle:)`、`songList(tab:songs:total:isActive:)`、移除自定义横向手势、设置页不挂 PlayerBar、去掉 drawer 隐式动画。
- `Sources/AppModel+Player.swift`：列表 0.75s / 设置 1.0s / 播放页 0.25s 发布节流。
- `Sources/UI/SettingsView.swift`、`README.md`、`使用说明.md`：最终免费声明。
- `docs/VERIFICATION-2.3.2.md`（本文件）。
