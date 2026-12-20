# 验证记录 · 云盘音乐 iOS 2.2.2（歌词 / 偏移 per-song 三端口径 + 同步提示弹窗开关）

- 日期：2026-12-20（Asia/Shanghai）
- 仓库：https://github.com/favorite-s/cloudmusic-ios ；tag `v2.2.2`
- 代码提交：`1c9cbcd0ff081fb002c7688c5ca718c64ee978f9`（再之后只有文档 / 截图；24 屏截图 run 在 `2338801`，UI 完全一致；`1fa7d61` 的构建被后续 push 取消）
- 版本：**2.2.2 (42)**；Bundle ID `com.yunpanyinyue.cloudmusic`；iOS 16.0+
- 上一版：2.2.1 手势 / 流畅度 / 歌词搜索大卡片 / 自动同步取消修复见 [`VERIFICATION-2.2.1.md`](VERIFICATION-2.2.1.md)；2.2.0 本地音乐 / 导入 / 已下载 / 设备歌词 / 账号库见 [`VERIFICATION-2.2.0.md`](VERIFICATION-2.2.0.md)。

## 0. 本轮用户要求

1. **歌词修改 / 歌词偏移调整是针对这首歌，不是全局**。
2. 电脑版（`session-fc04ea8b…`）、安卓版（`session-2b404c39…`）三方共读同一同步文件，**三方必须统一**。
3. 在设置里加一个开关，可以**关闭同步弹窗提示**。

## 1. 云构建

- 运行：**#50591991616** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50591991616
- 结果：**success**
- Artifact `CloudMusic-unsigned-ipa`（ID `17352081709`）：
  - `CloudMusic-2.2.2-unsigned.ipa`：**2,113,528 字节**
  - SHA-256：`c62d636cef5f64e5977ce590f94c19638eb680c9d1767285233e781c103a17e4`
  - `CloudMusic-2.2.2-ipa.zip`：2,104,248 字节；SHA-256 `31d5be6626261667178d42b99048054a0fb264e86524bf29a9c044e897645b13`
- Artifact `CloudMusic-build-logs`（ID `17352620047`）：**36/36 单测**通过（SyncLogicTests 16；新增 1 条 per-song 测试）。
- 构建：`a51869a`、`2338801`（50590509204）、`1fa7d61`（50591929452，被后续 push 取消）success；最终 **`1c9cbcd` — #50591991616**（per-song 统一 + 同步提示弹窗开关 + 锁屏歌词 + media type audio）出包。
- `project.yml` / `AppModel`：2.2.2 / 42；Info.plist 其余未变。

## 2. 三端统一的 per-song 歌词 / 偏移口径

### 2.1 共享同步文件（不变，逐 id）

```json
"lyrics":       [{"id": "云盘 song id", "text": "[00:00.00]…", "updatedAt": 179…}],
"lyricOffsets": [{"id": "云盘 song id", "offset": 500, "updatedAt": 179…}]
```

- **每条记录只属于一个 song id**；`lyrics[]` 与 `lyricOffsets[]` 互不全局，也没有“全局 offset”字段。
- 合并：逐 id 比较 `updatedAt`，较新者胜；同 `updatedAt` 但内容 / 偏移不同 → 本地较新（上传）；缺 `updatedAt` = 0。
- **无记录 = 该歌没有自定义歌词 / 偏移 0**，不代表删除；没有歌词 / 偏移删除墓碑。
- 上传 / 下载都按 id 原样保留其他歌的记录；不能因改 A 而覆盖或丢掉 B。
- **offset 单位 ms，有符号**：正值 = 歌词更早出现。iOS `time = progress + offset/1000`；Android `pos = positionMs + offset`；PC `effective = positionMs + offsetMs`（`parseLyric` 将 line.ms − offset）→ 三端同号。
- 步进 **±500ms**；clamp **±30000ms**（iOS 已是；Android 下一构建加；PC 由 ±15000 调整为 ±30000，PC 上限不阻碍本口径）。
- **重置**：把当前歌写为 `offset=0` 且 `updatedAt=now` 的记录（较新的 0 覆盖旧值）；只影响本歌；同步上传后其它端也归零，其他歌不受影响。
- 设备层（已下载 / 本机导入）canonical：换词 / 编辑 / 偏移只写设备层（`local_lyrics.json` + 同名 `.lrc`）；登录且**当前账号云盘库仍包含该 song id** 才镜像账号层（`lyrics[]` / `lyricOffsets[]`）参与共享同步；账号层不能覆盖设备层。本机导入 `local:` 永不写同步。
- **镜像条件三端统一为“仅当前账号云盘库含 id”**：Android `inCloudLibrary(sid)`（不含收藏）；iOS 2.2.2 已把旧 `songs || favorites` 改为仅 `songs.contains(id)`；PC 已通知按仅库。

### 2.2 iOS 审计（2.2.2 现状）

- 存储：`chosenLyrics[song.id]`、`lyricOffsets[song.id]`、`deviceLyrics.chosen/auto/offsets[song.id]` —— 全部 per-song；没有全局 offset 设置（`settings` 里没有 lyricOffset 字段）。
- 播放：`startPlayback` / `restorePlaybackIfNeeded` / `loadLyrics` 都按当前 `song` 调 `offset(for:)`；`lyricOffsetMs` 只是当前歌 UI 缓存，`stopPlayback` 清 0；无记录 0；换歌不沿用上一首。
- 操作：`adjustLyricOffset` / `resetLyricOffset` 只写 `currentSong.id`；`LyricSearchView` / `LyricEditorView` 保存时带打开时的 `song`；`useChosenLyric(song:)` 只写该 id。切歌 / 自动下一首都走 `startPlayback` → 重新加载。
- 搜索卡片预览：只在 `isCurrentTarget` 时用当前 `progress + lyricOffsetMs` 高亮；打开非当前歌只预览，不高亮、不套当前歌偏移。
- 同步：见 §2.1；`SyncLogic.merge` 按 id 合并；归一化；`reloadCurrentLyricsFromStore` 设备歌只读设备层。
- **2.2.2 改动**：`shouldMirrorDeviceLyric` 去掉 favorites 条件 → 仅 `songs.contains(id)`；`/status` 增 `playback.lyricOffsetFromStore`、`playback.lyricOffsets`、`playback.chosenLyrics`、`playback.deviceLyricOffsets`；新增 per-song 单测。
- 单测 `SyncLogicTests.testLyricsAndOffsetsArePerSongAndResetScoped`：
  - local：A 歌词新（3000）/ A offset=0（3000，归零）/ B offset=-500（2000）；remote：A 旧歌词（1000）/ A offset=500（1000）/ B 歌词（2000）/ B offset=-500（2000）。
  - 合并后：lyrics 2 条（A 新、B 保留）；offsets 2 条（A=0、B=-500）；B updatedAt 仍 2000。**36/36 通过**。

### 2.3 Android 审计确认（session-2b404c39… 回执）

- Android 代码本就 per-song：`PlayerActivity.loadOffset()` 切歌先 `offsetMs=0` 再读本歌 `.off`；`shiftOffset` 只写当前歌 `.off`（含写 0，mtime 刷新 → `updatedAt`）；`LyricLive.offset = LyricCache.readOffset(song.id)`；`chosen` 用 `i:<id>`；`LyricSync` 的 `lyricOffsets[]` / `lyrics[]` 逐 id。
- 镜像只用 `inCloudLibrary(song.id)`（不含收藏）；设备层只从本歌 `.off` 读；`local:` / 不在库的下载 id 不写账号层、不 markDirty。
- 已确认同意 **clamp ±30000ms** 并在下一构建给 `shiftOffset` 加 clamp、`loadOffset` 读到旧值也 clamp；步进仍 ±500；`pos + offset`；无全局泄漏。
- 结论：Android 与 iOS 的 per-song / 归零 / 镜像 / 同步语义一致（Android 下一构建带 clamp）。

### 2.4 PC 最终确认 + Android 9.19.2（同步以 PC 为基准）

- 用户已明确：**以后同步问题统一在电脑版会话（session-fc04ea8b…）做，以 PC 为基准指挥 iOS / Android**；iOS 不再主动改同步协议，跟随 PC 最终口径。
- PC 最终确认（已完成 per-song 改造）：
  - per-song id；`lyrics[] {id,text,updatedAt}` / `lyricOffsets[] {id,offset,updatedAt}` 不变、不新增字段；逐 id 较新者胜；无记录=无/0，不代表删除；`local:` / `local:online:` 不写共享字段。
  - 偏移按 song id；±500 步进；**clamp ±30000**；正 offset=歌词更早（`effective=pos+offset`）；归零写 `offset:0` + 刷新 updatedAt 的记录（可同步）；PC 已去掉云盘歌全局 `settings.lyricOffsetMs`；旧全局值只一次性迁给“当前正在播放的那一首”，随后清零（无当前歌则丢弃）。
  - chosen 按 id；账号 `chosen_lyrics.json i:<id>`（updatedAt 用 at）；设备层 canonical；`lyrics:choose` 仅当前账号库含该 id 时镜像账号 chosen/offset 并触发同一名单 sync；设备层 / 在线试听 / 本机导入不写共享。
  - 合并 / 上传：按 id 合并本机 + 远端写回本机；本机较新 / 云端缺 / 同时间不同 → 补传；上传前重读最新共享文件再合并（保留其它设备旧 id 条目）写回完整数组；远端较新写回账号层后重读当前歌词 / 本歌偏移（不动设备层）；二次同步稳定不再上传。
  - **tie = local 确认一致**：iOS `SyncLogic.merge` 仅 `remote.updatedAt > local.updatedAt` 才用远端；相等保留 local；`needsUpload` 覆盖 `local > remote`、相等但内容 / 偏移不同、local 独有；已有单测 `testSameTimestampDifferentLyricsCountsAsLocalNewer`。无 chosen 删除墓碑语义（清缓存只清自动缓存；要改就新文本覆盖）——iOS 一致。
  - PC：121/121 单测 + 22 项安装版 A/B 探针通过（旧全局→当前歌 A=500/B=0；后 A=1000/B=-500；chosen 各归各）。
- Android 9.19.2（1023，未发布，staging 仍回滚）：`shiftOffset` 累加后 clamp ±30000、`loadOffset` 旧值也 clamp、步进 ±500；镜像仅 `inCloudLibrary(song.id)`；`lyricOffsets[] {id,offset,updatedAt}`；归零写 `.off` 0 + mtime 刷新；切歌 / onResume 先归零再读本歌；`LyricLive.offset` 按 song.id；`LyricSync` 逐 id。APK 4,935,018 B SHA-256 `E0C8687EA583D7ABF241E2D3912CEF28FA5136CC6020947BE35F35991A96F859`。
- iOS 侧此前审计发现的 PC 全局 offset / 透传未合并问题，PC 已在本轮修复；**三端最终一致，PC 为同步基准**。iOS 与 PC 唯一需要 iOS 确认的 tie=local 已核对通过；本轮之后不改同步字段。


## 3. 同步提示弹窗总开关（设置 → 云同步）

- 旧「自动同步完成提示」改名 **「同步提示弹窗」**；持久化沿用 `AppSettings.autoSyncToast`（默认 `true`，兼容已有关/开设置；无新 key）。
- 新增 `AppModel+Sync.showSyncToast(_:isError:)`：`settings.autoSyncToast == false` 时直接 return。
- 以下全部改走该 gate（关闭后都不弹）：
  - `requestManualSync`：运行中排队提示「正在同步，完成后会显示结果」；
  - `syncNow`：未登录、运行中「正在同步，请稍候…」、手动完成、手动失败、自动上传成功、自动失败；
  - 自动同步失败重试 Toast 也随开关关闭（重试本身照常）。
- 关闭后仍照常：同步执行、失败重试（15/45/120s）、`persistedSync.lastError / lastSyncAt / dirty` 更新、设置页状态行、`/status.sync`、`/logs`。
- 保留不 gate：「当前歌曲已从其他设备删除」——这是同步合并后的数据丢失警告，不是同步状态提示。
- 设置 UI：`SettingsView` 同步卡片里 toggle 行改名 + 新 hint（说明自动 / 手动进行中、排队、成功、失败都会弹；关闭全部不弹，状态仍可看）。
- 旧用户：之前关过「自动同步完成提示」→ 现在同样是关闭全部同步提示；之前开 → 保持开。

## 3.3 锁屏 / 通知中心 / 控制中心显示**当前歌词**（2.2.2 追加）

- 需求：用户截图（锁屏 / 通知中心“正在播放”卡片）只有歌名 + 歌手，要求“通知要有歌词显示”。
- iOS 系统限制：`MPNowPlayingInfoCenter` 没有独立的锁屏歌词展示字段（`MPMediaItemPropertyLyrics` 不显示在锁屏）。做法（与常见音乐 App / Android 通知同一思路）：
  - 有当前歌词句（`currentLine` 有效、文本非空）→ 把系统现在播放的 **Artist（锁屏第二行）换成当前歌词**；
  - 无歌词 / 加载中 / 还没到第一句 → 回落显示歌手；
  - `MPMediaItemPropertyAlbumTitle` = 歌手（保留原歌手，部分车机 / 界面可见）；
  - `MPMediaItemPropertyLyrics` = 完整歌词文本（兼容表层；锁屏不显示）；
  - 只在 `currentLine` 改变时刷新 `MPNowPlayingInfoCenter`（`updateCurrentLine` 内 `if force || idx != currentLine → currentLine=idx; updateNowPlayingInfo()`）：换句才更新（不是 10Hz）；换歌 / seek / 调偏移 / 换歌词 / 自动歌词到达都会 `force` 触发；`lyrics` 为空时回落歌手。
  - 覆盖范围：锁屏、通知中心、控制中心、CarPlay / 蓝牙 Now Playing 的“第二行”均为当前歌词（系统若把该行截断，以系统显示为准）；完整歌词仍在 App 播放页；**不是**独立滚动歌词 / 灵动岛实时歌词。
- **灵动岛点按不回 App**：
  - 灵动岛 / 锁屏的“正在播放”是 iOS **系统 Now Playing**（由 `MPNowPlayingInfoCenter` 驱动），不是 App 自己的 Live Activity；系统没有给第三方“点击系统 Now Playing 卡片”的回调 / deep link API，不能像 App 内按钮一样自定义跳转；点按通常只展开 / 收起控制。
  - 2.2.2 追加 best-effort：`MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue`（明确声明音频媒体会话）；社区报告 iOS 26 上媒体类型缺失会导致“系统正在播放 / 灵动岛点按不能回 App”，加此字段后可让系统按音频 Now Playing 处理；但**不是保证**，是否需要 / 能否回 App 仍取决于系统行为。
  - 若必须“点灵动岛 → 打开 App / 播放页”，需要 ActivityKit **Live Activity** + `widgetURL` / `Link` deep link（或 iOS 26 NowPlaying 新框架的相应能力），但 Apple 对“正在播放类 Live Activity”有限制、且会与系统 Now Playing 卡片争夺展示；本轮未做（避免与系统卡片冲突 / 需要新 Widget Extension）。当前结论：**系统现在播放卡片没有可自定义的点击跳转；已做 media type 的 best-effort 缓解**。
- 验证：真机放一首带歌词的歌 → 锁屏 / 通知中心第二行应随歌词换句；暂停后保持当前句；无歌词歌回落歌手；切歌 / seek / 调偏移后立即更新。无法用模拟器截图验证（锁屏 / 通知中心需真机）。

## 4. 模拟器 UI 走查（25 屏）

- Workflow：`.github/workflows/ui-snapshots.yml`；运行：**#50590704690** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50590704690
- 状态：**success**（25 张截图 + 7 个 debug 证据）；断言 `version=2.2.2`。24 屏 run 在 `2338801`（与最终 `1c9cbcd` 的 App 内 UI 完全一致；最终只追加锁屏 NowPlaying 歌词 / media type，不在 App 截图内可见）。
- 重点图：`16-settings-sync`（新「同步提示弹窗」开关 + 新 hint）；`18-settings-about` / `07-drawer` / `05-settings` 等显示 2.2.2 (42)；`24-lyric-search`、`22-local-music`、`03-player`、`04-lyrics`、`21-main-playing` 保持 2.2.1 的 UI。
- 其余 25 张：`00-welcome`、`01-main`、`02-favorites`、`03-player`、`04-lyrics`、`05-settings`、`06-settings-light`、`07-drawer`、`08-light-player`、`09-support`、`10-downloaded`、`11-deleted`、`12-search`、`13-login`、`14-settings-library`、`15-settings-cache`、`16-settings-sync`、`17-settings-diagnostics`、`18-settings-about`、`19-scanning`、`20-settings-debug`、`21-main-playing`、`22-local-music`、`23-welcome-local`、`24-lyric-search`。
- 烟测：`/status` 断言 2.2.2；`/songs`、`/action/play`、`/screenshot.png` 通过（App 停在 `24-lyric-search`）。
- 2.2.2 没有改 UI 结构（只同步设置一行 toggle 文案 + 版本号），重新跑了全部 25 屏，保证截图 / 关于 / 抽屉版本一致。

## 5. 真机复测清单（装 2.2.2 后）

1. `/status` 应 `version=2.2.2`, `build=42`；原有数据保留。新增字段可见：`playback.lyricOffsetMs`、`playback.lyricOffsetFromStore`、`playback.lyricOffsets`、`playback.chosenLyrics`、`playback.deviceLyricOffsets`。
2. **per-song 偏移**：
   - 播 A → 点 +0.5 两次（offset=+1000）→ 切到 B → `/status.playback.lyricOffsetMs` 应为 0（或 B 自己以前的值），不是 1000；切回 A → 1000。再长按归零 A → A=0；B 不受影响。
   - 播两首歌分别换不同歌词：A 的 chosen 不出现在 B；`chosenLyrics` 计数随之增加；同步文件 `lyrics[]` / `lyricOffsets[]` 有各 id 独立记录。
   - 下载 / 本机导入歌曲：偏移 / 歌词写设备层；登录且当前云盘库含该 id 才出现在账号同步文件；退出 / 换号后仍保留本歌调整。
3. **同步提示弹窗开关**：设置 → 云同步 → 关闭「同步提示弹窗」→ 手动点「立即同步云端数据」/ 等自动同步 / 改歌词触发自动同步：顶部不再弹同步 Toast；设置页状态仍会变（同步完成 / 上次同步时间）；`/status.sync.lastError` 仍正确；重新打开开关，后续同步提示恢复。同步进行中连续操作仍不应弹「已取消」。
4. **锁屏歌词 / 灵动岛**：播放带歌词的歌 → 锁屏 / 通知中心“正在播放”第二行应随当前句变化（无歌词 / 未到首句显示歌手）；暂停保持当前句；seek / 调偏移立即更新；看灵动岛点按是否可回 App（若系统仍只展开控制，属系统 Now Playing 行为，App 无点击回调；已声明 media type audio 做 best-effort）。
5. **三端对拍**：同一账号 A/B 两首歌：
   - iOS 给 A 设 +500、选一版歌词；Android / PC 读到的 A 生效、B 不变；Android 给 B 设 -500、选另一版；iOS / PC 读 B 生效、A 不变；
   - 各端 `lyrics[]` / `lyricOffsets[]` 条数与 id 完全一致；`updatedAt` 较新者胜；归零记录跨端生效且不影响其他歌；
   - PC 按 §2.4 改造完成后，三端读取同一文件应完全一致。
6. **回归**：2.2.1 手势 / 封面旋转 / 歌词滚动与点空白 / 歌词搜索大卡片 / 自动同步取消修复；2.2.0 本地音乐 / 导入 / 已下载 / 设备歌词 / 账号库；2.1.0 排序 / strict-id；2.0.2 ATS。
7. 异常：设置 → 诊断与日志；`/status`（新字段）、`/logs`、`/screenshot.png`。

## 6. 验证边界

- **已实测**：2.2.2 构建 success；**36/36** 单测（含 per-song 合并 / 归零）；25 屏模拟器截图（2.2.2 版本 / 设置开关）；在线调试烟测；iOS per-song 代码审计。
- **未实测（需真机 / 其他端）**：真机 A/B 换歌时 `/status.playback.lyricOffsetMs` 的实际切换（代码路径审计 + 单测已覆盖合并 / 存储；无 UI 自动化触摸）；同步提示开关在真机上的关闭效果（模拟器截图确认 UI，行为靠代码 gate 审查）；**锁屏 / 通知中心歌词显示**与**灵动岛点按能否回 App**（模拟器截图看不到锁屏 / 通知中心；需真机；media type 只是 best-effort）；PC / Android 真机三方对拍（PC 121/121 + 22 项探针、Android 9.19.2 已确认；真机同文件对拍待三方安装）。 
- 2.2.2 的 25 张截图来自 run #50590704690（代码 `2338801`）；最终 `1c9cbcd` 只追加锁屏歌词 / media type，不影响 App 内 UI；`24-lyric-search` 仍用固定演示结果（不联网）；`13-login` 本轮正常。
- 三端共享文件格式未变；没有引入新的同步字段 / 没有删除墓碑语义。iOS 的 `autoSyncToast` 字段名保留仅为兼容已有设置，设置界面已显示为「同步提示弹窗」。
