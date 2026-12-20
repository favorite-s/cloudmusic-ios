# 验证记录 · 云盘音乐 iOS 2.2.2（歌词 / 偏移 per-song 三端口径 + 同步提示弹窗开关）

- 日期：2026-12-20（Asia/Shanghai）
- 仓库：https://github.com/favorite-s/cloudmusic-ios ；tag `v2.2.2`
- 代码提交：`233880199fbf952cd2637d879616924d4058abb2`（再之后只有文档 / 截图）
- 版本：**2.2.2 (42)**；Bundle ID `com.yunpanyinyue.cloudmusic`；iOS 16.0+
- 上一版：2.2.1 手势 / 流畅度 / 歌词搜索大卡片 / 自动同步取消修复见 [`VERIFICATION-2.2.1.md`](VERIFICATION-2.2.1.md)；2.2.0 本地音乐 / 导入 / 已下载 / 设备歌词 / 账号库见 [`VERIFICATION-2.2.0.md`](VERIFICATION-2.2.0.md)。

## 0. 本轮用户要求

1. **歌词修改 / 歌词偏移调整是针对这首歌，不是全局**。
2. 电脑版（`session-fc04ea8b…`）、安卓版（`session-2b404c39…`）三方共读同一同步文件，**三方必须统一**。
3. 在设置里加一个开关，可以**关闭同步弹窗提示**。

## 1. 云构建

- 运行：**#50590509204** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50590509204
- 结果：**success**
- Artifact `CloudMusic-unsigned-ipa`（ID `17350509962`）：
  - `CloudMusic-2.2.2-unsigned.ipa`：**2,112,744 字节**
  - SHA-256：`ee8aac7f6c0656b3fe26a61a948c1bfe5b1509f3f3bd5a85b6f723724de6f5d7`
  - `CloudMusic-2.2.2-ipa.zip`：2,103,032 字节；SHA-256 `aceab48a4caa21e028e696c3fd0132e8c47e29728c8f23306d80b5bbfe1a5acc`
- Artifact `CloudMusic-build-logs`（ID `17350963595`）：**36/36 单测**通过（SyncLogicTests 16；新增 1 条 per-song 测试）。
- 构建：`a51869a`（per-song 统一）与 `2338801`（+ 同步提示弹窗开关）均 success；最终以 `2338801` 出包。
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

### 2.4 PC 审计发现（已通知 session-fc04ea8b…，待 PC 收尾）

- `src/App.tsx`：云盘歌曲仍用**全局** `settings.lyricOffsetMs`（`handleLyricOffset` → `updateSettings({lyricOffsetMs: next})`，切歌 `setLyricOffset(settings?.lyricOffsetMs || 0)`）；只有 device / 本机歌曲走 `localLyrics.setOffset(songId)`。→ 需要改为 per-song（按 songId 存/读、切歌加载本歌、无=0），旧全局值不默认套所有歌。
- `electron/favoritesSync.js` 目前 `lyrics` / `lyricOffsets` 只透传（127-128、160-162），未按 id + updatedAt 合并；PC 自己也不写 → 请按 Android/iOS 统一合并 / 上传。
- 镜像条件按“仅当前账号云盘库含 id”；clamp 统一 ±30000；chosen 也按 id。
- 已发具体代码位置与对拍请求（A/B 两首歌各自 chosen/offset 互不影响；同步后三端一致）；**PC 改动与最终回执以后续 PC 会话为准**。iOS 这侧已完成可做部分（per-song 审计 / 仅库镜像 / 单测 / 诊断字段）。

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

## 4. 模拟器 UI 走查（25 屏）

- Workflow：`.github/workflows/ui-snapshots.yml`；运行：**#50590704690** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50590704690
- 状态：**success**（25 张截图 + 7 个 debug 证据）；断言 `version=2.2.2`。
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
4. **三端对拍**：同一账号 A/B 两首歌：
   - iOS 给 A 设 +500、选一版歌词；Android / PC 读到的 A 生效、B 不变；Android 给 B 设 -500、选另一版；iOS / PC 读 B 生效、A 不变；
   - 各端 `lyrics[]` / `lyricOffsets[]` 条数与 id 完全一致；`updatedAt` 较新者胜；归零记录跨端生效且不影响其他歌；
   - PC 按 §2.4 改造完成后，三端读取同一文件应完全一致。
5. **回归**：2.2.1 手势 / 封面旋转 / 歌词滚动与点空白 / 歌词搜索大卡片 / 自动同步取消修复；2.2.0 本地音乐 / 导入 / 已下载 / 设备歌词 / 账号库；2.1.0 排序 / strict-id；2.0.2 ATS。
6. 异常：设置 → 诊断与日志；`/status`（新字段）、`/logs`、`/screenshot.png`。

## 6. 验证边界

- **已实测**：2.2.2 构建 success；**36/36** 单测（含 per-song 合并 / 归零）；25 屏模拟器截图（2.2.2 版本 / 设置开关）；在线调试烟测；iOS per-song 代码审计。
- **未实测（需真机 / 其他端）**：真机 A/B 换歌时 `/status.playback.lyricOffsetMs` 的实际切换（代码路径审计 + 单测已覆盖合并 / 存储；无 UI 自动化触摸）；三端对拍要等 PC 改完 per-song + 合并（iOS / Android 已就位；Android clamp 下一构建）；同步提示开关在真机上的关闭效果（模拟器截图确认 UI，行为靠代码 gate 审查）。 
- 2.2.2 的 25 张截图来自 run #50590704690；`24-lyric-search` 仍用固定演示结果（不联网）；`13-login` 本轮正常。
- 三端共享文件格式未变；没有引入新的同步字段 / 没有删除墓碑语义。iOS 的 `autoSyncToast` 字段名保留仅为兼容已有设置，设置界面已显示为「同步提示弹窗」。
