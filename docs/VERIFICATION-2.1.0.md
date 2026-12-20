# 验证记录 · 云盘音乐 iOS 2.1.0（手势 / 平滑扫光 / 下方布局 / 我喜欢的排序）

- 日期：2026-12-20（Asia/Shanghai）
- 仓库：https://github.com/favorite-s/cloudmusic-ios （`main`，public；tag `v2.1.0`）
- 代码提交：`b934dd279c5736233443f2ec8abe70554ff82e82`（之后的文档 / 截图提交不改代码）
- 版本：**2.1.0 (30)**，Bundle ID `com.yunpanyinyue.cloudmusic`，iOS 16.0+
- 前一版记录：2.0.2 ATS 修复见 [`VERIFICATION-2.0.2.md`](VERIFICATION-2.0.2.md)；2.0.1 扫描 / 在线调试见 [`VERIFICATION.md`](VERIFICATION.md)。

> 本次改动的来源：用户真机反馈（封面/歌词页点击滑动要参考 Android；扫光一卡一卡；底部（红圈处）改为 Android 样式；我喜欢的排序不对），以及 PC / Android 两个会话共同对拍的排序规则。
> 已实测：云构建、**35/35 单测（含三端固定向量）**、22 屏模拟器截图、在线调试 HTTP 烟测。
> 未实测：真机手势的实际触摸体验、真实账号 33 条收藏在 iOS 上的最终显示顺序（需装 2.1.0 后读 `/songs?scope=favorites` 核对）；扫光流畅度为观感，无法由截图自动验证。

## 1. 云构建（GitHub Actions）

- 运行：**#50582094655** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50582094655
- 结果：**success**（2026-12-20 12:44 UTC 左右）
- 环境：macos-15 runner，Xcode 16.4，iPhoneOS 18.5 SDK，Release `-sdk iphoneos`（arm64），未签名
- Artifact `CloudMusic-unsigned-ipa`（ID `17348451401`）：
  - `CloudMusic-2.1.0-unsigned.ipa`：**2,019,753 字节**
  - SHA-256：`d6136abc39a712d123f6902947f76245a221ef3d13375d1551b99e9083803b9b`
  - 原始 zip：`CloudMusic-2.1.0-ipa.zip`，2,010,156 字节，SHA-256 `267a4e12ae7c855c8a8828933822a4baaca4e7d4c0d228e19c6428784cff282f`
- Info.plist 复核：2.1.0 / 30、最低 iOS 16.0、ATS 仅 `NSAllowsArbitraryLoads: true`、`NSLocalNetworkUsageDescription`、`_cloudmusic._tcp`、`UIBackgroundModes audio`、无签名。
- 编译：成功；首次跑单测因新增测试的 `[Int]` 字面量无法匹配 `[Int64]` 失败（`8d973d9` 的 run #50581357803 在 Run logic tests 失败），改成整型字面量后 `068b86d` 通过 34/34；加入 strict-id 与三端向量后最终 `b934dd2` 通过 **35/35**。
- 最终单测日志：
  ```
  CryptoSupportTests   4 tests
  LyricsLogicTests     3 tests
  NameLogicTests      13 tests   （新增 4 个「我喜欢的」排序/向量测试）
  SyncLogicTests      15 tests
  Executed 35 tests, with 0 failures
  ** TEST SUCCEEDED **
  ```

## 2. 「我喜欢的」排序：三方统一规则与 strict-id

### 2.1 用户看到的问题

真机 `/status`：`sortMode=0`，`favorites=33`，`planFavorites=30`，但 `/songs?scope=favorites` 顺序是扫描 / 曲库顺序（截图中 8–17 号文件大小递增），不是 Android 的收藏时间顺序。原因：`LibraryOrganizer.buildPlan` 的 `plan.favorites` 是从 `ordered`（本地 sortMode 排序后的曲库）过滤出来的，完全没有按 `addedAt` 排。

### 2.2 最终统一规则（三端锁定 · id-first，不改共享 JSON）

1. 每个显示组：**ts = 组内所有匹配收藏记录的最大 addedAt**（缺 / 非正 = 0）。
2. ts>0 的组在前、ts 降序；ts=0 的组全部排最后。
3. 同 ts（含都为 0）按 **UTF-16 code unit 降序**（不用 locale / 曲库 index）：
   **代表行 song id 字符串 → 代表行 rawName → size → titleKey**（titleKey 仅最后兜底）。
   - JS 不把 id 转 Number；Java `String.compareTo` / JS `<` / iOS UTF-16 比较结果一致。`"999" > "900" > "1000"`（不是数值比较）。
4. 代表行 = 组内**已收藏**版本中 `size` 最大者；size 相同取 **id 字符串较小者**；id 缺失再按 name 稳定。
5. 收藏页固定用此顺序，**不受**本地音乐 sortMode 影响；搜索仅过滤。
6. **strict-id 收藏匹配**：有非空 `songId` 的收藏只按 id 匹配（不再同名+同 size 回退）；只有缺 id 的旧收藏才回退 name+size（大小缺失只比名字）。
   - 这是 PC 在真实 33 条数据上发现的第二个不一致：iOS 旧 `favoriteMatched` 会把同名同 size 的其他副本误判为已收藏（`favoriteMatched=50`，而实际 33 条）。这会导致心形、bestFav 代表、组内 max addedAt 与 tie 全部偏移（如摄影艺术 iOS/PC 旧代表 125551… vs Android 523621…）。
   - Android `isFavoriteFast` 一直 strict-id；PC 已改 `buildFavoriteLookup`/Store；iOS 已改 `SyncLogic.favoriteMatched`。
7. 不改共享 JSON 字段。

### 2.3 iOS 实现

- `Sources/Logic/NameLogic.swift`
  - 新增 `LibraryOrganizer.orderFavorites(_:addedAtByRepId:titleKeyByRepId:)`：ts 降序 / 0 垫后；tie = id 字符串 UTF-16 降序 → rawName → size → titleKey；`utf16Descending` 自实现。
  - 新增 `LibraryOrganizer.favoriteDisplaySongs(plan:activeSongs:favoriteIds:favorites:)`：strict-id 匹配出每组 max addedAt 与 titleKey，再调用 `orderFavorites`。
- `Sources/AppModel.swift` `rebuildDisplay()`：`plan.favorites = LibraryOrganizer.favoriteDisplaySongs(...)`；不再沿用 `ordered`；`locateCurrentIfPossible` 等仍按代表行映射。
- `Sources/Logic/SyncLogic.swift` `favoriteMatched`：有 id → `fid == song.id`；无 id → 同名 + 同大小（大小缺失只比名字）。
- 代表行：`buildPlan` 的 `bestFav` 原本就是「已收藏成员中 size 最大、同 size 取 id 较小」（见测试断言）；保持。
- 适用：本地音乐 / 我喜欢的 / 搜索 / 删除 / 收藏心形 / 组 ts / 组代表 / 排序 / 当前歌定位。

### 2.4 三端对拍

- 与 PC 会话（`session-fc04ea8b…`）、Android 会话（`session-2b404c39…`）多轮确认；最终一致：**id-first + strict-id + 组内 max addedAt + 代表最大 size / 同 size 小 id**。
- PC 提供合成固定向量 `D:\yds\favorites-sort-vector.json`（organize=true, mergeSameName=true）：
  `expectedDisplayIds = ["g2","h1","999","900","800","1000","700","z0","600"]`。
  - g 组：g1 addedAt=600 / g2=100，但组 ts=max=600；代表取 size 更大的 g2（不是按 addedAt 选 g1）→ 第一；
  - h 组：同 size 的 h1/h2 取 id 较小者 h1 → 第二；
  - ts300：999 > 900 > 800 > 1000（字符串）；ts200：700；ts0：z0 > 600；
  - **iOS 单测 `testFavoritesDisplayOrderMatchesThreeWayVector` 直接跑通同一向量**，并断言 `favoriteRepByRawId["g1"]=="g2"`、`h2→h1`；35 项全过。
- 真实 33 条收藏：PC（strict-id 后，mergeSameName=true 口径）与 Android 真机均得到 **28 组**，前 8 名称：情话、摄影艺术、你走以后1.0、走着走着就散了、爱情错觉、安徒生的小说、牵丝戏、再见；代表：摄影艺术=`523621285785826357`、肩上蝶=`823341285785765208`、缺氧=`623971285784726989`；PC 新版顺序在 `D:\yds\favorites-sort-actual-pc.json`，Android 逐项一致。
  - 为了按用户当前设置（mergeSameName=false）对拍，PC 另生成了同 33 条数据的 **30 行** PC 顺序：`D:\yds\favorites-sort-actual-pc-merge-false.json`（mergeSameName=false，organize=true）。前 12 位与 28 组版相同；第 23=起风了（旧版）`423931285789712860`，之后 和平分手、维也纳的冬天，第 26=`徐良 - 那时雨` `223321285783179556`、第 27=`买辣椒也用券 - 起风了` `124541285776762019`，再 预谋(1)、我们、眼泪的错觉。
  - 待 2.1.0 装到真机后用 `/songs?scope=favorites` 与这 30 行逐项核对（见 §5）；若一致即可宣布三端真实数据对拍通过。
  - 相同 merge 设置下，同一显示组的 ts / 代表 / tie 规则三端一致；显示行数由 merge 设置决定（28 vs 30 是正常差异）。
- Android 原 33 条（未分组）的 tie 段向量也发给 iOS；`orderFavorites` 的 id 字符串比较与之相同（`924031… > 825251… > 825111…`，`"999" > "900" > "1000"`）。

## 3. 手势 / 扫光 / 下方布局改动

### 3.1 封面页 / 歌词页手势（对齐 Android）

- 封面页：整个上半区（封面 / 歌名 / 歌手 / 两行歌词 / 空白）`contentShape` + `onTapGesture` 或上滑（`DragGesture` 垂直主导且 `dy < -36pt`、`|dy| > 1.2|dx|`）→ 歌词页；带轻触反馈。
- 歌词页：
  - 点歌词行（行 `.highPriorityGesture(TapGesture)`）→ `seek(to: line.time - offset)`（暂停时保持暂停）；
  - 点空白处（ScrollView `.onTapGesture`，行高优先级不触发）→ 回封面页；
  - 从顶部 290pt 内下滑（垂直主导、`dy > 36pt`，`startLocation.y` 全局坐标；`.simultaneousGesture(DragGesture)` 不打断 ScrollView）→ 回封面页；从歌词中间下滑仍只滚歌词；
  - 右上角「歌词 / 封面」按钮保留；左上角向下箭头仍退出播放页。
- 保持：切歌后歌词页 `scrollToCurrent(anchor:.center)`；点句 seek 后 `currentLine` 重新居中（沿用原逻辑）。
- 注意：SwiftUI 手势没有自动化 UI 测试（CI 只能截图）；这是本次需要真机手动确认的重点。

### 3.2 扫光流畅

- 模型：`addPeriodicTimeObserver` 0.25s → **0.1s**（当前行切换 / 进度条 / 滚动更跟手）；`savePlaybackState` 由每 4 tick 改每 10 tick（仍约 1 秒一次落盘）。
- 新增 `Sources/UI/SmoothKaraokeText.swift`：
  - `TimelineView(.animation(paused: !isPlaying))` 每帧用「上次 progress + 经过时间（上限 0.85s；暂停不外推）」重算 `LyricsLogic.sweepProgress`；
  - `time / lineIndex / text / isPlaying` 变化立即重新锚定（seek、偏移、切歌、停播）；
  - 用于封面页两行歌词、歌词页当前行、底部播放条歌词（均 `KaraokeText` → `SmoothKaraokeText`）；其它行仍是静态 `Text`。
- 碟片：封面大碟 Timer 30→60Hz；底部迷你碟 60Hz、24°/s。
- 这是观感指标，无法用单测/截图自动断言；请真机看：长句扫光边界应连续移动、暂停停住、切歌/拖进度立即对齐。

### 3.3 底部播放条（用户红圈处，对齐 Android `buildPlayerBar` / `DiscView`）

- 新增 `MiniDiscCover`（`Sources/UI/MainScreen.swift`）：42pt 圆形封面、24°/s 旋转（播放时）、外圈进度环（环色=当前歌词颜色）、未加载时蓝绿渐变占位；无中孔。
- 文本：歌名 15pt semibold；第二行改为**帧级扫光当前歌词**（`SmoothKaraokeText`）；无歌词回落「歌手 · 大小」；未到第一句显示第一句。
- 按钮：上一首 36 / 播放 48（主题蓝渐变 + 阴影）/ 下一首 36，均为圆底；去掉旧的顶部 2pt 进度线；圆角 22；保留整条点击封面/歌名进播放页。
- 旧 `SongCover` 方形封面 + 顶部进度线 + 裸图标按钮已移除。

### 3.4 播放页下方（对齐 Android `PlayerActivity` 布局）

- 进度条：`PlayerSeekBar` 改为水平 `HStack`：左侧进度条/可拖 knob；右侧 `当前/总长`（如 `1:06/2:48`）一行；不再有下方左右两个时间。
- 偏移：只保留 `歌词 -0.5s`、`歌词 +0.5s` 两个胶囊（移去中间的「偏移 0.0s」显示与点击）；**长按任一胶囊**可把偏移归零 + Toast（替代旧的中心归零；Android 无中间数值，隐藏复位保留功能）。
- 工具行：`换歌词` / `下载`（动态文案）改为两个等宽纯文字按钮，无图标、无圆点；文案/行为沿用原有下载状态（下载中 / 已下载 / 重试下载…）。
- 颜色：6 点色卡保持；选中外圈 24pt。
- 控制行：模式 36 圆底（sub 色图标）/ 上一首 48 圆底玻璃 / 播放 72 主题色圆 / 下一首 48 圆底玻璃 / 红心 36 圆底玻璃（`HeartButton` 新增 `backgroundDiameter`）；间距 6 / 18 / 8 / 18 / 8 依 Android。
- 底部面板高度增大，封面 / 歌词区域相应收缩；由模拟器截图确认无裁切。

## 4. 模拟器 UI 走查（22 屏）

- Workflow：`.github/workflows/ui-snapshots.yml`（`-uiDemo` 演示数据；不连云盘）
- 运行：**#50583441323** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50583441323
- 状态：**success**（22 张截图 + 7 个 debug 证据文件）；`21-main-playing` 为新增：我喜欢的 + 新版底部播放条。
- 备注：首次截图 run #50582335226 在最后 HTTP 烟测失败（新增的 `21-main-playing` 没带 `-uiDebugServer`，服务未启动）；给该屏补上 `-uiDebugServer` 后重跑 #50583441323 成功（详见 §4）。
- 新增 / 变化的截图：`02-favorites`（addedAt 新→旧：素颜 (Live)、在人间、起风了、青狐媚、摄影艺术）、`03-player`（新下方布局）、`04-lyrics`、`08-light-player`、`21-main-playing`（新底部播放条 + 我喜欢的）、`05/06/18/20`（版本 2.1.0）。
- 在 `ui-snapshots.yml` 的 HTTP 烟测：断言 `version == 2.1.0`、`/status`、`/songs`、`/logs`、`/screenshot.png`、`POST /action/play`，输出 `DEBUG_SMOKE_OK`；证据在 `docs/debug-smoke/`。
- 22 张：`00-welcome`、`01-main`、`02-favorites`、`03-player`、`04-lyrics`、`05-settings`、`06-settings-light`、`07-drawer`、`08-light-player`、`09-support`、`10-downloaded`、`11-deleted`、`12-search`、`13-login`、`14-settings-library`、`15-settings-cache`、`16-settings-sync`、`17-settings-diagnostics`、`18-settings-about`、`19-scanning`、`20-settings-debug`、`21-main-playing`。

## 5. 真机复测清单（装 2.1.0 后）

1. 覆盖安装 `CloudMusic-2.1.0-unsigned.ipa`（同 Bundle ID 数据保留；不需要卸载）。
2. **在线调试**：设置 → 在线调试 应仍运行（地址 `http://192.168.8.121:8899`）；`/status` 应为 `version=2.1.0`。
3. **我喜欢的排序**：打开「我喜欢的」→ 最上面应是最新收藏；`GET /songs?scope=favorites&limit=100` 的 id 顺序应与 addedAt 降序一致。核对 `/status`：`favorites=33`、`favoriteMatched=33`（strict-id 后不再是 50）、`planFavorites`（取决于合并设置）。与 PC / Android 用相同 mergeSameName 设置的真实样本对拍：前 8 名应为 情话、摄影艺术、你走以后1.0、走着走着就散了、爱情错觉、安徒生的小说、牵丝戏、再见（若 iOS 开的合并设置与 PC 样本相同）；`摄影艺术` 代表 id 应为 `523621285785826357`（不再是旧的 `125551285786034974`）。
4. **手势**：封面页点任意上半区 / 上滑 → 歌词页；歌词页点句 seek、点空白回封面、顶部下滑回封面、歌词中间下滑只滚动；右上角按钮；退出箭头。
5. **扫光**：长句（如黄沙 / 起风了）扫光边界连续移动；暂停停住；拖进度 / 切歌 / 调偏移后立即对齐；封面页两行歌词与歌词页、底栏扫光同步。
6. **下方**：底部播放条应为旋转圆形封面（外圈进度）+ 扫光歌词 + 36/48/36 圆按钮；播放页下方为进度条 + 当前/总长、两个偏移胶囊、文字工具行、圆底控制行；长按偏移胶囊可归零。
7. 2.0.2 已验证的同步 / 扫描 / 在线调试 / 播放下载等回归（2.1.0 只改了上述部分与 strict-id 匹配；strict-id 会改变心形显示与合并代表，请观察）。
8. 如遇异常：设置 → 诊断与日志 → 详细日志；或在线调试 `/logs` + `/status` + `/screenshot.png`。

## 6. 验证边界

- **已实测**：构建成功；35/35 单测（含 strict-id、id-first、组 max、三端固定向量）；22 屏模拟器截图（新增 21-main-playing）；在线调试 HTTP 烟测；真机 2.0.2 曾验证自动同步成功（33 条收藏、12:25 上传/删旧成功、12:27 无上传变更）。
- **未实测**：真机上的实际扫光流畅度 / 手势体验（无自动化触摸测试）；2.1.0 安装后真实 33 条收藏在 iOS 的最终显示行/顺序（等真机 `/songs?scope=favorites` 对拍）；合并设置不同导致的显示组数差异（PC/Android 样本 28 组 vs iOS mergeSameName=false 的 30 行）需按相同设置比较。
- 真机 2.0.2 的 `DefunctConnection` 自动重试与 ATS 修复仍保留；2.1.0 未改 ATS / 在线调试协议。
- 兼容：`favoriteMatched` strict-id 后，同名同大小的其他副本不再显示红心 / 不计入组内收藏；这是有意的三端统一（Android 一直如此）；缺 id 的旧收藏仍按 name+size 回退。
