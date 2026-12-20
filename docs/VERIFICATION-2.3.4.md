# 验证记录 · 云盘音乐 iOS 2.3.4（页面切换过渡动画 / 滑动时暂缓 progress / 播放图标居中）

- 日期：2026-12-20
- 仓库：https://github.com/favorite-s/cloudmusic-ios；测试分支 `lx-sources`（**未 tag、未 push main、未发布**）
- 版本：**2.3.4 (49)**；不改同步 schema
- 前序：2.3.3 设置返回缓存复用 / 设置前台冻结 progress / 列表 1.0s；2.3.2 原生 TabView 双页 / 设置不挂 PlayerBar；2.3.0 LX + B。

## 0. 用户反馈（2.3.3 真机）

1. **现在基本上都流畅**，只是**页面滑动/切换有轻微掉帧卡顿**，希望再流畅；**页面之间切换增加 UI 过渡动画**。
2. 附图：**底栏中央播放按钮的 play 图标不在圆心**（暂停态，白色三角明显偏右）；**“看看其他按钮图标，有问题修复”**。

## 1. 2.3.4 改动

### 1.1 页面切换轻量过渡动画
- `AppPage` 改为 `Hashable`；`LoggedInRoot` 的页面内容放进 `ZStack`：
  - `pageContent.id(model.page)` → 任何 `page` 变化（云盘音乐 ↔ 最近播放 / 本地音乐 / 已下载 / 已删除 / 设置）都触发插入/移除过渡；
  - `.transition(model.pageTransition)`：`AnyTransition.asymmetric` = **opacity + 18pt offset**，前进（云盘→子页/设置）新页从右淡入、旧页向左淡出；返回相反；`.animation(.easeInOut(duration: 0.24), value: model.page)`。
  - 只动 opacity + transform（不参与布局、不做整份列表的 spring 几何动画 / rebuild），不重复 2.3.1 的大列表重建式卡顿；2.3.3 的返回缓存复用保留。
  - `pageTransitionPush` 在 `selectPage` 按页面深度设定（library 0 / 子页 1 / settings 2）。
  - 从抽屉进页面：`selectPage` 里先 `withAnimation(.easeInOut(duration: 0.18)) { isDrawerOpen = false }` 只让抽屉滑出，页面独立淡入；不再让大列表参与同一布局动画。
  - PlayerBar 仍独立于过渡；NowPlayingView 原有 spring 淡入保留；`LocalOnlyRoot` 的 本地音乐↔已下载 也套同样过渡。
- 静态截图不能证明动画本身；需真机看：云盘→设置/最近/本地等应为 0.24s 轻滑淡入，返回方向相反，不卡。

### 1.2 页面滑动/滚动时暂缓 progress 发布
- 发现：即使 1.0s 发布，整页 `LibraryPage`（两页 TabView）仍会每 1s 重算，若恰好落在原生分页/滚动动画中 → 轻微掉帧。
- `libraryPager` 增加**被动** `DragGesture(minimumDistance: 8)`（不改任何 `@State`、不接管手势、不做翻页逻辑）：
  - `onChanged` → `model.noteUserDragging()`：`interactionSuppressUntil = now + 0.35s`；
  - `onEnded` → `noteUserDragEnded()`：`+0.65s`（覆盖翻页回弹/滚动减速）。
- `handleTick`：`!isPlayerPresented && now < interactionSuppressUntil` 时**不发布 progress**（`interactionSuppressUntil` 非 `@Published`，本身不触发任何视图重算）；松手后自动恢复；播放页不受影响；设置页原有“前台不发布”保留。
- 即：左右翻页 / 上下滚动期间不再有 1s 的整页重算撞进动画；停止后下一次 tick 立刻追上进度；锁屏歌词在拖动期间最多延迟 ~1s，松手即恢复。
- 仍使用原生 `TabView(.page)`（2.3.2 的 ViewPager2 等价）；列表 1.0s / 播放页 0.25s 不变。

### 1.3 播放图标 & 其他图标审计
- 根因：2.3.0 对齐 Android 时给 **play.fill** 加了安卓式右移，但 SF Symbols 已做光学对齐：
  - 底栏 `MainScreen.barControl`：`.offset(x: model.isPlaying ? 0 : 1.5)`；
  - 播放页 `NowPlayingView.controlsRow`：`.offset(x: model.isPlaying ? 0 : 2.5)`。
  - 用户截图实测（1279×2781）：暂停态底栏蓝色圆 bbox x 957–1094（圆心 1026），白色 play 三角 bbox x 1013–1053（中心 1033）→ **偏右 7px ≈ 2.15pt**；y 中心一致（2583）。2.3.3 快照 `21-main-playing.png` 播放态 pause.fill 中线 x=917.5 vs 圆心中线 918 → 居中；证明偏移只来自 play 的手动 offset。
- 修复：**删除两处 `.offset`**，play/pause 均由 `ZStack` 居中，使用 SF Symbols 原生 alignment rect（底栏 pause 实测已居中；play 去掉 1.5pt 后仅剩符号自身约 0.65pt 光学差，肉眼居中）。
- 全量审计 `Sources/UI` 的 `.offset(x:/y:)` 与图标容器：
  - 其余 `offset` 只有 progress 滑块、唱片旋转/Timeline 动画、欢迎页入场位移，非图标居中；
  - 播放页 `glassControl`（上一首/下一首 48pt）、模式按钮、HeartButton、底栏上一首/下一首/模式/红心、`CircleIconButton`（菜单/地球/排序/扫描/返回）、设置与抽屉图标，都是 `ZStack` 或固定 `frame(width:height:)` 居中，无手动水平偏移 → 不改；
  - 播放态 pause.fill 在底栏/播放页均实测居中；`heart.fill`、backward/forward、repeat 等按 SF Symbols 原生光学对齐显示，正常。
- 因 2.3.4 尚未交付，本轮图标修复直接并入 2.3.4 构建（版本仍 2.3.4 (49)）。

## 2. 验证（2.3.4）

- 构建：**#50618010337**（commit `2315aac`，分支 `lx-sources`）**success**，**38/38 单测**；IPA **2,372,832 字节** SHA-256 `63e98273f9376850a4676f4622f532eb43c3dee09c7fd98fd336ab1f33c84f46`；zip 2,361,253 字节 SHA-256 `4649d6433cdff033c44141d2c81dac2e35a54414b6ef9b9dee4f90893679dce9`（测试包，不发布）。
- 快照：**#50618015442**（commit `2315aac`）**success**，**27 屏**；`21-main-playing.png` 播放态 pause 仍居中；`03-player.png` / `05-settings.png` 正常，版本 v2.3.4 (49)；LX 烟测 17/17、晴天 27 条 2030ms、qs 320k m4a 试听 2135ms `isPlaying=true` `error=""`。
- 需真机复测：
  1. 页面切换：云盘 → 设置 / 最近 / 本地 / 已下载 应 0.24s 轻滑淡入；返回方向相反；不卡、不闪。
  2. 主页左右滑、上下滚动：滑动/滚动中无 1s 重算，松手后进度与底栏扫光恢复连续；不误触播放。
  3. 播放/暂停：底栏蓝色圆 + 播放页大蓝圆的 play 图标居中；pause 仍居中；其他图标（上/下一首、模式、红心、header 图标）正常。
  4. 回归 2.3.3：设置返回快、设置滚动顺、免费声明；LX 17/17、晴天 27、qs 320k m4a；B 只增改不删。
- 未做：A 整理文件夹、上传/上传查重；PC 评论/流式/倍速/可视化/四源打分未跟进；不发布。

## 3. 文件

- `Sources/AppModel.swift`：`AppPage: Hashable`、`pageTransitionPush`、`pageTransition`、`interactionSuppressUntil`、`noteUserDragging/Ended`、`selectPage` 方向 + 抽屉 0.18s 滑出、`pageDepth`。
- `Sources/UI/MainScreen.swift`：`LoggedInRoot` `ZStack` + `.id(page)` + `.transition` + `.animation(value: page)`；`LocalOnlyRoot` 同；`libraryPager` 被动 `DragGesture`；底栏 play `.offset` 删除。
- `Sources/AppModel+Player.swift`：`handleTick` 拖动期间跳过 progress 发布。
- `Sources/UI/NowPlayingView.swift`：播放页 play `.offset` 删除。
- `docs/VERIFICATION-2.3.4.md`（本文件）。
