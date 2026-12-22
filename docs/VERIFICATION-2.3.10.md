# 验证记录 · 云盘音乐 iOS 2.3.10（搜索编辑态退出：收起键盘按钮/点空白/左缘右滑/系统收键盘监听；启动 rebuild 正则缓存去掉 2 次重复）

- 日期：2026-12-22
- 分支：`lx-sources`；版本 **2.3.10 (55)**；未 tag / 未 push main / 未发布；schema 未改。
- 保留 2.3.9 提交式搜索/编辑中卸载重列表/索引/超时收紧、2.3.8 同步优化/胶囊、2.3.7 设备隔离/merge 默认 true、2.3.6 整理、2.3.5 歌词。

## 0. 用户反馈

> “不能左侧右滑收起键盘，或者说没有收起键盘的动作或按钮”（在 2.3.9 上）。

## 1. 2.3.9 真机现场（已复现并确认 bug）

- `http://192.168.8.121:8899/status`：`version:2.3.9 build:54`（2.3.9 最终包已装上）；page=library、searchText=空、playing=true。
- 截图（`ios-live-239-screen.png`）：搜索编辑提示页显示中，搜索框仍有蓝色光标/焦点，但**系统键盘已经收起** → `searchEditing=true` 未退出：列表隐藏、只有两行提示，**页面没有任何“收起/完成/取消”按钮，左缘右滑也没有处理** → 用户被卡在提示页。
- 日志：`18:57:37.930 [search] edit begin`、`18:58:02.160 [search] edit begin`，之后没有 `[search] edit end`、没有 `[search] apply`；期间 `18:58:00 [player] begin`（通过锁屏/底栏恢复播放）。说明系统隐藏键盘不一定让 SwiftUI `@FocusState` 变 false，`onChange(of: focused)` 不触发。
- **2.3.9 临时绕法**：点搜索框让键盘再出现 → 按键盘“搜索”（空词亦可）→ onSubmit 会 `focused=false` 回列表；或杀 App 重开。
- 2.3.9 搜索打字：未捕获到 `[search] apply`（用户没提交过搜索）；用户反馈从“打字卡”转为“收不起键盘”，说明键盘输入已可用；仍需 2.3.10 装后实测。

### 1.1 追加反馈：聚合在线搜索近 1 分钟 + 在线结果没有大小 MB

- 现场 `/online/sources`：**17 个种子 LX 源全部 enabled**（`enabledCount=17`）；每个脚本有多个平台，search provider 数量远大于 1。
- 用户搜索“红豆”后 `/action/lx-search?q=红豆` 45ms 命中缓存：**28 条结果、4 个平台失败**；`/logs` 在 19:03:34 有 `[online] debug search q=红豆 tracks=28 errors=4`（2.3.9 无分阶段耗时日志，首搜 ~1 分钟由用户反馈 + 代码路径确认）。
- 慢点：
  1. `loadEnabled` 把 17 个源按 **每批 3 个串行**加载（6 轮）；`fetchScriptText` 按 raw → gh-proxy → ghfast **串行**，每项 25s timeout + session resource 35s，单脚本最坏 75s；**无磁盘缓存**，每次冷启动首搜都重下 17 个脚本；boot 每个可等 25s。→ 首搜近 1 分钟。
  2. `search` 必须等**全部 provider** 结束才返回；provider timeout 28s；UI 一直全屏“聚合搜索中…”，最快的源 1s 有结果也不显示；同查询缓存只 90s。
  3. `OnlineSearchTrack` 无 size 字段/行内无 MB。LX 搜索项大多只给 `interval` + 品质（如 最高 flac / 320k），没有真实字节数。

**2.3.10 在线搜索改动**：
1. **脚本加载**：`loadEnabled` 17 源**一次并行**；`fetchScriptText` 原始链接 + gh-proxy + ghfast **同时竞速**（先成功即返回并 cancel 其余）；`fetchOneScript` 6s、session request 6s/resource 12s、boot 10s；**脚本磁盘缓存 3 天**（`Caches/lx-script-cache/<id>-<hash>.js`）；打开在线搜索页就 `preloadOnlineSources()` 与输入并行加载。
2. **增量结果**：新增 `OnlineSearchProgress`；每完成一个 provider 就按 provider 顺序合并/去重回调 `onProgress`，UI 立刻显示已有结果，顶部显示「还在聚合：已返回 x/y 个平台…」，可先试听；全部完成/超时后按旧语义汇总错误（单平台失败仅在该平台无成功结果时上报）。`providerTimeout 28→9s`；同关键词缓存 90→300s（命中 ~45ms）；新增 `[online] search start/preload loaded/progress x/y/search done ... took=ms/cache hit` 日志。
3. **显示大小 MB**：`OnlineSearchTrack.sizeBytes/sizeEstimated/sizeLabel`；`normalizeSearchItem` 先尝试 raw 的 `size/fileSize/filesize/_size/sizeBytes/...`（字节数或 “12.3 MB/KB/GB”；忽略 “320k” 这种品质串），没有则按 **时长 × 该平台最高音质码率** 估算（24bit/hi-res/master 1800k；flac/ape/wav/lossless 900k；320k/128k 等取数字；默认 320k）；估算结果在行内显示 **「· 约 X MB」**，真实值显示精确 MB；debug `/action/lx-search` sample 增 `size/sizeBytes/estimated`。
   - 说明：搜索阶段无法逐个取真实文件（取链/HEAD 28 首太慢）；“约”是按时长与最高品质估算，试听解析仍按原链路。不关闭用户任何音源，17 个仍全部参与。
   - 预计（待装后实测）：首次搜索先显示最快源结果（约 1–4s），总时长 ≤ ~9s provider + 加载（并行竞速/缓存后约 1–3s）；再次打开/同查询秒回；启动后首搜不再重下 17 个脚本。

## 2. 2.3.10 改动

### 2.1 搜索编辑退出（四层）
1. **显眼「收起键盘」按钮**：提示页（顶部对齐 `padding(.top,64)`，避免被键盘挡住）新增胶囊按钮 `keyboard.chevron.compact.down 收起键盘`（accent 描边、Haptic、accessibilityLabel「收起键盘并显示列表」）；点击 → 父级 `searchDismissSignal &+= 1`。
2. **点提示空白处**：提示页 ZStack 底层 `Color.clear.contentShape(Rectangle()).onTapGesture` → 同样退出。
3. **屏幕左缘向右滑**：`libraryEdgeBack` 在 `searchEditing` 时优先分支：`startLocation.x <= 36`、`translation.width > 48`、横向>纵向×1.4 → Haptic + 退出编辑；非编辑态保持原有返回上一页逻辑。
4. **系统收键盘监听**：`LibrarySearchBar` 增加 `.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification))`——若 `focused` 仍为 true（系统隐藏键盘但焦点残留），主动 `focused=false`、`onFocusChange(false)`、`applyIfNeeded()` → 退出编辑、应用当前草稿、恢复列表。根治 2.3.9 卡提示页。
- 以上统一通过父级 `dismissSignal` → 子视图 `.onChange(of: dismissSignal)`：`focused=false` + `onFocusChange(false)` + `applyIfNeeded()`；**应用当前草稿**（有输入就按该词搜索；未输入就回原列表），键盘收起、列表恢复。
- 提示文案补充“也可以从屏幕左缘向右滑收起”。
- 手机静音/锁屏/退后台导致的 keyboardWillHide 同样会退出编辑并应用草稿（返回时是结果列表，不留隐藏列表状态）。

### 2.2 启动 rebuildDisplay 1.3s ×3 → 缓存正则 + 去掉重复构建（2.3.9 日志发现）
- 2.3.9 启动日志（18:57）：
  - `[perf] rebuildDisplay page=library songs=1156 took=1307ms`
  - `[perf] rebuildDisplay page=library songs=1156 took=1289ms`
  - `[perf] rebuildDisplay page=library songs=1156 took=1307ms`
  - server ready 29.806 → life active 29.930 → 账号 active 32.712 → sync start 34.514 → remote 36.283（list=258ms download=1509ms）→ sync ok 36.292（**took=1777ms**）。总 6.49s 里 3.9s 是 rebuild。
- 根因：`SongName.versionBase` 每首歌每轮调用 `replacing()` → `try? NSRegularExpression(pattern:)` **每次重新编译**；1156 首 × 多轮（bracket/version 后缀）≈ 数千次编译 → 一次重建 1.3s。
- **修复**：`NameLogic` 增加静态 `regexCache` + `NSLock`（`cachedRegex`，≤256 条），`replacing`、`stripUploadTimestamp`、`stripNumericIdSuffix`、`trackNo`、`isNonMusic` 全部走缓存；同一 pattern 只编译一次。
- **去掉 2 次启动重复 rebuild**：
  - `activateAccount` 的 else 分支：`applyAccountIdentity` 刚 rebuild 完，删除多余 `rebuildDisplay()`（保留 `locateCurrentIfPossible`）；
  - `restorePlaybackIfNeeded` 末尾：恢复 currentSong/queue/歌词不改 songs/favorites/deleted，删除 `rebuildDisplay()`；
  - 启动只剩 `applyAccountIdentity` 一次 rebuild（+ init 空 songs 的快速 rebuild）。
- 预期：rebuild 由 1.3s → 几十 ms；启动总 6.49s → ~3s 内；收藏切换/设置返回/整理等所有 rebuild 同步受益。

### 2.3 2.3.9 真机实测（可对比 2.3.5 基线）
- **自动无变化 sync**：18:59:29.924 start → 30.059 done **took=135ms**（`up-to-date skip file=... list=126ms`）——2.3.5 自动无上传 1.053s、回前台 22.4s/98.4s；快约 8×，只 1 页 list、不下载/不写盘。
- **启动 sync**：18:57:34.514 start → 36.283 remote（list=258ms、download=1509ms）→ no upload **took=1777ms**；2.3.5 启动 6.94s。但启动总时长被上面 3×1.3s rebuild 拖到 6.49s（2.3.10 修）。
- 2.3.5 基线：启动 6.94s、回前台 9.60s+0.82s、改词 4.57s、手动无上传 1.16s、自动 1.05s、网络切换 98.4s 超时。
- 2.3.9 未捕获上传/收藏变更 after（用户没提交搜索、无收藏改动）；装 2.3.10 后补。

## 3. 验证（2.3.10）

- 构建：**最终 #51050418251**（commit `fa94251` = 代码 `cacfd0c`；commit 只多 2.3.10 快照/文档）**success，45/45 单测**；**最终 IPA 2,491,489 字节 SHA-256 `7ef3c8024babd6f3a4b8812d70052454ad16511de54978902c29d5d155869af2`**；zip 2,479,524 字节 SHA-256 `3dad742e54371e704bc882ea1cc6f2f58d9dd610d89def1d64d8a59530ef1c79`（测试包，不发布；旧 `72c9a519…` 的 117cab5 包作废——kw 无 duration 行没有 MB）。注：117cab5 的 run 整体 failure 是 lx-probe/lyric-probe 被取消，build job 与产物本身 success。快照后补：无 duration 的在线结果也按「典型 4 分钟 × 最高音质」估算并标「约」。
- 快照：**#51042536625**（commit `117cab5`，与最终仅差“无 duration 估算”数据逻辑，UI 相同）**success，27 屏**；LX 烟测 **`lx-test 17/17`（2131ms）**、**`lx-search 26 条 / 1743ms`**（2.3.9 快照 27 条 / 3024ms；真机旧首搜 ~1 分钟）；size 字段已有：index 3 飞长道 qs 320k→`2.6 MB`（estimated=true, 2,752,000 B）、index 0 飞长道 kw 因无 duration 在 117cab5 为空（最终 cacfd0c 按 4 分钟估补上）。
  - `lx-play?index=3` 本次 `ok:false`：index 3 为飞长道·汽水《晴天（杰伦）》，源取链失败后回退到星澜；错误为 **星澜上游域名解析失败 + 星澜汽水备用线路“未授权用户每日上限 10000 次今日已用完”**（`failures.suffix(3)` 只显示最后 3 条）。`lx-test` 17/17 与搜索均正常，属外部取链源波动/配额，非搜索/大小改动回归；试听链路未改（仍 20s 预算/回退）。
- 真机待验：
  1. 点搜索框 → 顶部提示页 + 「收起键盘」按钮；**直接点「收起键盘」** → 键盘收起、列表恢复；有草稿则按草稿过滤。
  2. 点提示空白处 → 同上；**屏幕左缘右滑** → 同上。
  3. 点搜索框打字 → 用系统下滑/隐藏键收起键盘 → 应自动退出编辑、【显示已应用的搜索结果】，不再卡提示页（日志 `[search] edit end` + `apply`）。
  4. 打中文拼音/候选/退格仍应跟手（2.3.9 提交式输入保持）；键盘“搜索”/搜索胶囊仍正常。
  5. 播放中/锁屏再回来：不发生“列表一直隐藏”。
  6. 启动：`[perf] rebuildDisplay` 应消失或很小（<100ms）；启动到 sync done 明显缩短；自动 sync 仍 ~135ms。
  7. 回归：收藏/整理/搜索/设备隔离/同步。

## 4. 文件

- `Sources/UI/MainScreen.swift`：`searchDismissSignal`；提示页重构（顶部对齐、收起键盘按钮、点空白、左缘右滑）；`libraryEdgeBack` 编辑分支；`LibrarySearchBar.dismissSignal` + `.onChange` + `keyboardWillHideNotification` 监听；`import Combine`。
- `Sources/Logic/NameLogic.swift`：静态正则缓存（cachedRegex）。
- `Sources/AppModel.swift`：activateAccount 去掉多余 rebuild；版本 2.3.10 (55)。
- `Sources/AppModel+Player.swift`：restorePlayback 去掉多余 rebuild。
- `project.yml`、`ui-snapshots.yml` assert。
