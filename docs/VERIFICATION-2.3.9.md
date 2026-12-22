# 验证记录 · 云盘音乐 iOS 2.3.9（搜索键盘打字卡死修复：提交式搜索 + 编辑中卸载重列表 + 索引）

- 日期：2026-12-21
- 分支：`lx-sources`；版本 **2.3.9 (54)**；未 tag / 未 push main / 未发布；schema 未改。
- 保留 2.3.8 同步提速/同步胶囊/2.3.7 设备歌曲隔离/`mergeSameName` 默认 true/2.3.6 整理与 2.3.5 歌词。

## 0. 用户反馈

> “搜索唤出键盘打字很卡，基本上打不了”（2.3.8 真机；2.3.6 曾做 LibrarySearchBar 局部 draft/focus + 160ms 防抖 + 只过滤预建 base，仍未解决）。

现场：`192.168.8.121:8899` 连接被拒（PC 探测 ICMP 通、TCP 8899 拒；App 未在前台/调试未开），没有 2.3.8 现场日志；本次依据代码路径 + 用户描述修复。

### 0.1 2026-12-21 20:23 现场核对（重要）
- PC 恢复 8899 后抓 `/status`：**`version: 2.3.5, build: 50`**（page=settings；sync 无 `lastTookMs/lastTrigger` 字段）→ **真机实际运行的是 2.3.5；2.3.6~2.3.8 从未真正安装**（用户以为 2.3.8）。所以“搜索打字仍卡”是 **2.3.5 旧代码**的现象，不能证明 2.3.6 之后的修复无效；2.3.9 才首次真机验证。
- 已用 `git show 54d37c6`（2.3.5 代码）核对：`searchText.didSet { if oldValue != searchText, page != .settings { rebuildDisplay() } }`（**每键**重建 activeSongs/收藏匹配/buildPlan/双页过滤）；`LibraryPage @FocusState searchFocused` + `TextField(text: $model.searchText)` → 与用户“打不了”完全吻合。
- 2.3.5 现场同步基线（日志 202 行）：启动登录后 sync **6.937s**（list+download 2.833s + 上传/校验/删旧 4.104s；20:22:05 session expired→20:23:02 重新登录的 56s 是登录，不算同步）；回前台 23:25:17.998→27.600 **9.602s**，紧接着 30.137→30.957 **0.820s** 无上传第二轮（旧版连续触发）；改歌词 chosen saved→upload ok **4.566s**（debounce 0.729s + sync 3.837s）；手动无上传 **1.163s**；自动无上传 **1.053s**。→ 2.3.9 装后用于对比 2.3.8 同步优化。
- **装 2.3.9 后必须核对**：设置→关于显示 `2.3.9 (54)`，`/status` 为 `version:"2.3.9", build:"54"`；若仍是 2.3.5 则没覆盖成功（装错 IPA/签名）。8899 现可读，装后抓 `[search]` 与 `[sync] ... took`。

## 1. 为什么 2.3.6~2.3.8 的修复不够

1. **160ms 防抖在中文输入法/慢速按键下仍逐键触发过滤**：
   - 拼音组合、候选词选择期间经常每次按键间隔 >160ms（或候选停顿 >160ms）；防抖到点就把拼音串/中间态写入 `model.searchText` → `applySearchFilter()` → `LibraryPage` 整体失效 → 双页 TabView / 两页 `ForEach(Array(list.enumerated()))`（1000+ 项）重算 + 多个 @Published 同时变化 → 主线程被占，键盘输入被吞/候选卡住。
   - 取消候选/继续输入又触发下一次；中文场景几乎每个字都在过滤 → “基本上打不了”。
2. **编辑时 1Hz progress 还在发布**：列表页每秒一次整个 `LibraryPage`（含 TabView 两页）重算，键盘焦点时同样打断。
3. **键盘弹出时下面仍挂着完整重列表**：即便输入框本身很小，`TabView(.page)` + 双页 1140 行/滚动容器仍在键盘下参与布局/渲染；焦点变化、键盘安全区、输入法候选条变化时开销放大。
4. 提交时 `applySearchFilter` 对 1000+ 首每首调用 `displayTitle/displayArtist`（SongName 解析/正则/小写）再过滤，提交瞬间也有可优化空间。

## 2. 2.3.9 改动

### 2.1 搜索输入：打字期间完全不碰 model / 列表（提交式）
- `LibrarySearchBar` 重写（`MainScreen.swift`）：
  - **移除 `@EnvironmentObject model`、移除 160ms 防抖 Task**；只保留 `@State draft` + 自己的 `@FocusState` + 传入的 `initialText/externalText/onApply/onFocusChange` 闭包。
  - **打字 / 中文拼音组合 / 候选选择 / 退格（非空）期间：只改本视图 42pt 的 `draft`，不调用 onApply** → 不改 `model.searchText`、不过滤、不重建 LibraryPage/TabView、不发 progress。
  - **真正应用时机**：键盘“搜索”（`onSubmit`）、新增的“搜索”胶囊按钮（仅 `draft != externalText` 时出现）、清空 X、失焦（`focused=false` 时 `applyIfNeeded`）、退格删到空（立即恢复全列表）。
  - 应用后 `focused=false` 收键盘；外部清空（切页/空状态按钮）经 `externalText` 同步回 draft；`onDisappear` 通知结束编辑。
- `AppModel.applySearchText(_:)`：仅值不同才 `searchText = value`（didSet → applySearchFilter）；日志 `[search] apply q=... results=... took=...ms`。
- `AppModel.setSearchEditing(_:)` + 非 @Published `isSearchEditing`：日志 `[search] edit begin/end`；`selectPage` 清零。
- **编辑中跳过 1Hz progress**（`AppModel+Player.handleTick`）：`isSearchEditing && appIsActive && !isPlayerPresented` 时不发布 progress/当前行（列表页本来 1s 发布一次，会整页重算）。失焦下一 tick 立即恢复；退后台（appIsActive=false）仍更新锁屏歌词；打开播放器不受影响。

### 2.2 编辑中卸载重列表
- `LibraryPage` 新增 `@State searchEditing`（由 `onFocusChange` 同步）：
  - `searchEditing == true` 时**不渲染 `libraryPager`（TabView 双页）/ `statusRow` / `songList`**，只显示轻量占位：
    - “输入歌名或歌手后点「搜索」”
    - “打字时列表暂停刷新，确认搜索后显示结果”
  - 搜索框、标题/tabs 仍保留；键盘弹出时页面只剩 header/search/tabs/小提示 → 输入法候选、退格、拼音组合都与 1140 行列表无关。
  - 提交 / 点搜索 / 失焦 / 清空后 `searchEditing=false` → 列表恢复并显示已应用搜索结果；`onChange(of: model.page)` 与 `selectPage` 双保险清零；`onDisappear` 结束编辑。
  - 演示截图 `12-search`（非聚焦、已应用“许嵩”）不进入编辑态，界面与 2.3.8 一致。

### 2.3 预计算搜索索引
- `AppModel` 新增：`libraryLocalSearchKeys` / `libraryFavoriteSearchKeys` / `displaySearchKeys`（`[String]?`）。
- 一旦 base 变化（`rebuildDisplay`）就置 nil；**第一次非空搜索时**为当前 base 建一次小写索引 `displayTitle + "\n" + displayArtist + "\n" + rawName`（deleted 页仍只 rawName，保持旧语义）。
- `applySearchFilter` 改为 `filterByKeys`：`keys[i].contains(q)`，不再对每首歌重复 `SongName.of/displayTitle/displayArtist/lowercased`；后续搜索同一 base 直接复用索引。
- 搜索语义保持不变：歌名 / 歌手 / 原始文件名 contains（deleted 仅文件名）；清空恢复 base；`visibleSongs`、`visibleTotal`、subtitle、两 tab 结果一致。

### 2.4 交互路径确认
- 聚焦 → 键盘弹出 / 列表隐藏 / 进度暂停 → 打字（仅 draft）→ 按键盘“搜索”或点“搜索” → apply → 失焦 → 列表恢复过滤结果 + 进度恢复。
- 清空 X：`draft=""` + `onApply("")` 立即恢复全列表；仍在编辑态（键盘保留）→ 列表隐藏，按搜索/失焦回来。
- 退格到空：`onChange(of: draft)` 当 `newValue.isEmpty && externalText != ""` → `onApply("")`（唯一在编辑中触发的 model 更新，且只发生一次）。
- 外部清空（切页/空状态“清空搜索”）：externalText 同步 draft；切页也重置 searchEditing/isSearchEditing。
- 焦点因点“搜索”按钮/点行播放/切页/滚动等丢失：`onChange(of: focused)` → `onFocusChange(false)` + `applyIfNeeded`；`onDisappear` 只结束编辑不应用。
- `isSearchEditing` 非 @Published，设置它不触发任何视图重算。

### 2.5 网络超时/重试收紧（据 2.3.5 现场 98.4s 超时）
- 2.3.5 现场：20:27:46 `[sync] start` → 20:29:24 `[sync] fail: 请求超时。` = **98.4s** 才失败（网络切换/debug server DefunctConnection 期间）；随后同场景 1.67s 成功。旧 `downloadFileData` 25s×2 + `followCloudRedirects` 最多 8 跳×15s + 取直链 20s + `plainSession` resource 90s 叠加可达 90s+。
- 2.3.9 同步专用超时：
  - `listFolder(timeout:)` 新增参数；`listRootFilesAll` 根目录 list 20→**10s**（1 页）。
  - `resolveStreamURL(timeout:redirectTimeout:)`：同步取直链 20→**8s**；`followCloudRedirects` 每跳 15→**5s**、最多 8→**4 跳**；名单数据 GET 15→**8s**。
  - `downloadFileData`：**超时不再做第二次白等**（立即抛错，交给 sync 15/45/120s 退避重试）；403/416 仍快速重试一次。
  - `plainSession.timeoutIntervalForResource` 90→**45s**（每任务上限）；其它扫描/上传正常路径不受影响（list 默认 20s；上传 PUT 40s 保持）。
  - 效果：最坏单次 sync 不再挂 90s+；网络好时仍是原 0.4–3s 快路径。

## 3. 验证（2.3.9）

- 构建：先前 **#50791761264**（commit `5fc7729`）success 45/45（IPA SHA `89e16b…`）；据 2.3.5 现场 98.4s 超时追加 §2.5 超时收紧后，最终构建 **#50801296643**（commit `aea2d92`）**success，45/45 单测**；**最终 IPA 2,472,319 字节 SHA-256 `5b6cd61b1273b92f8581c77f85000407e1f21384e6335c150775f0db3378fc63`**；zip 2,459,469 字节 SHA-256 `99886bb74dca7d66270b0336893359b0d3f329a48268b19c876c0d468ffddb08`（测试包，不发布；请用此最终包，旧 `89e16b…` 作废）。
- 快照：**#50791771449**（commit `5fc7729`；与最终 `aea2d92` 仅差 CloudClient 超时常量，UI 完全相同）**success，27 屏**；`12-search.png` 仍正常显示「许嵩」11 条/曲库 18 首（非编辑态不显示编辑提示，搜索框/已同步 11:46 胶囊正常）；`01-main`/`02-favorites` 2.3.8 同步胶囊保留；`05-settings`/`24-lyric-search` 正常；LX 烟测 17/17、晴天 27 条 3024ms、qs 320k m4a 2101ms `isPlaying=true` `error=""`。编辑态提示/搜索按钮需真机看（未纳入模拟器截图脚本）。

### 3.1 2.3.9 真机复测（2026-12-22 18:57-18:59，版本已确认 2.3.9 build 54）
- **自动无变化 sync**：18:59:29.924 start → 30.059 **took=135ms**（`up-to-date skip ... list=126ms`）——对比 2.3.5 自动无上传 1.053s / 回前台 22.4s / 98.4s 超时，快约 8×，只 1 页 list、不下载/不写盘。
- **启动 sync**：account active 18:57:32.712 → startup trigger 34.020 → sync start 34.514 → remote 36.283（list=258ms download=1509ms）→ no upload **took=1777ms**；但启动总 6.49s（server ready 29.806→36.292）里 **3.9s 是 `rebuildDisplay` 1307ms×3**（见 2.3.10 修复：正则缓存 + 去掉 2 次重复 rebuild）。
- **搜索**：日志两次 `[search] edit begin`（18:57:37.930 / 18:58:02.160），**无 `edit end`/`apply`**；当前截图显示「提示页 + 搜索框仍有光标 + 系统键盘已收起」→ 2.3.9 退出 bug：系统隐藏键盘但 @FocusState 仍 true，无按钮/左缘手势退出。2.3.10 修（收起键盘按钮/点空白/左缘右滑/keyboardWillHide 监听）。用户反馈从“打字卡”变为“收不起键盘”，说明输入本身已改善；提交搜索/上传/收藏 after 待 2.3.10 实测。
- 真机（关键，待用户装 2.3.9）：
  1. 点搜索框：应只出现键盘 + 轻量提示；**连续打中文拼音/候选/英文/快速退格**——逐键应跟手，不再吞字/卡死；观察日志只应有 `[search] edit begin`，打字过程没有 `[search] apply`。
  2. 按键盘“搜索”或点新增“搜索”胶囊：日志 `[search] apply q=... took=..ms`（预期十几~几十 ms、一次索引+contains）；键盘收起、列表显示结果。
  3. 在“我喜欢的”/最近/本地/已下载/已删除页搜索同样应流畅；删除页仍只按文件名匹配。
  4. 播放中搜索：编辑期间底栏扫光/进度暂停，提交或失焦后恢复；退后台锁屏歌词仍更新。
  5. 清空 X / 退格到空 / 外部清空 / 切页：状态正确，不残留“编辑中”导致列表不出现。
  6. 回归 2.3.8：同步胶囊/快路径/设备隔离/merge 默认 true/整理。

## 4. 文件

- `Sources/UI/MainScreen.swift`：重写 `LibrarySearchBar`（提交式、无 EnvironmentObject/防抖）；`LibraryPage` 的 `searchEditing` 状态、编辑中卸载重列表与轻量提示、`onChange(page)` 重置；保留搜索胶囊/同步 UI。
- `Sources/AppModel.swift`：搜索索引字段与 `searchHaystack/filterByKeys`；`applySearchText`、`setSearchEditing`、`isSearchEditing`；`applySearchFilter` 改索引过滤；`selectPage` 重置编辑；rebuild 时索引作废；搜索日志。
- `Sources/AppModel+Player.swift`：`handleTick` 编辑中跳过 progress。
- `AppModel.swift` 版本 2.3.9 (54)；`project.yml`；`ui-snapshots.yml` assert。

> 说明：目前没有 2.3.8 现场日志（8899 被拒），无法确认是否还存在 SwiftUI TextField/系统输入法层面的问题；本轮从根上移除了“打字期间任何 model/列表/进度更新 + 键盘下重列表”，并加了提交耗时日志，装 2.3.9 后如仍异常可按 `[search]` 日志与是否进入编辑态继续定位。
