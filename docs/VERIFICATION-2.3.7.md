# 验证记录 · 云盘音乐 iOS 2.3.7（账号同步排除设备歌曲 / mergeSameName 默认 true；含 2.3.6 搜索输入与整理）

- 日期：2026-12-20
- 仓库：https://github.com/favorite-s/cloudmusic-ios；测试分支 `lx-sources`（**未 tag、未 push main、未发布**）
- 版本：**2.3.7 (52)**；不改同步 schema
- 2.3.6：搜索输入局部状态 + 防抖 + 只过滤；`_YYYYMMDD[_HHMMSS]` 上传时间戳 / 纯数字 `_N` 后缀整理（含 9277 澄清）。2.3.7 在其上加入 PC 主持的用户新口径。

## 0. 用户 / PC 新口径

- 用户：“同步是跟着账号走，本地下载的除外”。
- PC 主持（已改 PC；Android 9.19.11 已实现整理规则）：
  1. **设备歌曲排除账号同步**：已下载的云盘歌曲、本机导入、在线试听，其歌词/偏移/chosen 只走设备层；不再镜像账号层、不进共享 `lyrics/lyricOffsets`、不触发同步；账号远端 lyrics/offset 不得覆盖设备层；收藏仍跟账号；下载时账号已有词/offset 迁到设备层（只补空）保留。
  2. 整理合并规则三端一致：`_YYYYMMDD_HHMMSS` / `_YYYYMMDD` 与 `^(\d+)_(\d{1,3})$`；无 9277 特判。iOS 2.3.6 已做；Android 9.19.11 已做；PC 已补。
  3. **默认值**：`mergeSameName` 默认 true 三端统一（Android mergeDuplicates 默认 true；PC 已改）；已有用户显式设置不改。

## 1. 2.3.7 改动（账号同步与设备隔离）

- `AppModel+Local.swift` 新增：
  - `deviceOwnedLyricIDs()`：`downloads` 中 `.done` 的 songId、`localMusicFiles.keys`、`onlineStreamURLs.keys`、`chosenLyrics/lyricOffsets` 中 `lx:` / `local:` 前缀 id。
  - `accountSyncLyrics()` / `accountSyncOffsets()`：账号层要同步的行 = `chosenLyrics` / `lyricOffsets` 过滤掉上述设备 id。
- `AppModel+Lyrics.swift`：
  - `shouldMirrorDeviceLyric(_:)` → **恒 false**（不再因“仍在云盘 songs 里”镜像）。`useChosenLyric` / `adjustLyricOffset` / `resetLyricOffset` 的设备分支只写 deviceLyrics（+ sidecar），不写账号 chosen/offset、不调用 `markSyncDirtyAndSchedule`。
  - `offset(for:)` 设备歌曲**只读设备层**，删除对账号 `lyricOffsets` 的回退；下载/登录/同步前的 `migrateAccountLyricsToDeviceIfNeeded` 会“只补空”把账号词/偏移迁到设备层。
- `AppModel+Sync.swift`：
  - 3 处构造 `SyncLocalState`（首轮 local、上传前重读 latestLocal、真正上传 uploadState）的 lyrics/offsets 改为 `accountSyncLyrics()` / `accountSyncOffsets()` → 设备歌曲不进共享行、不触发歌词/偏移上传。
  - `applyMergedSyncResult`：把合并结果里的 lyrics/offset 先按 `deviceOwnedLyricIDs()` 过滤再写入账号 `chosenLyrics` / `lyricOffsets` → 远端旧镜像行不会覆盖/进入本机账号层；设备歌曲当前歌词只从 deviceLyrics 读（`reloadCurrentLyricsFromStore` 已是设备优先）。
  - `syncNow` 在首轮 local state 前调用 `migrateAllDownloadedLyricsToDeviceIfNeeded()`，避免旧下载歌还没迁设备层时因过滤丢词。
  - 收藏 `favorites` / `favoriteRemoved` / `deletedEvents` 仍按原账号规则同步（PC：收藏仍跟账号；设备歌曲也不影响收藏）。
- 说明：账号共享文件里旧的设备歌曲歌词/offset（升级前镜像的）在本机不会再被应用；本机后续任意一次上传会因 uploadState 过滤而把它们从新共享文件中去掉；没有改动时不会主动为“清理”触发一次上传。PC 同口径。
- `Models.swift`：`AppSettings.mergeSameName` 默认 **true**；`init(from:)` 缺省字段也 true；已保存 JSON 里显式 `false` 仍解码为 false（不覆盖老用户选择）。
- 2.3.6 的搜索输入优化、整理规则、UI 全保留。

## 2. 验证（2.3.7）

- 构建：**#50626050789**（commit `6fd016a`）success，45/45 单测；随后发现设置页提示仍写「默认关闭」→ 改文案（commit `09845c0`），最终构建 **#50627116735**（commit `09845c0`）**success，45/45 单测**（原 44 + `AppSettingsDefaultTests.testMergeSameNameDefaultsTrueAndExplicitFalsePreserved`）；最终 IPA **2,425,331 字节** SHA-256 `d40f700cc9a8a8d68c6e3385079b66423c92dbfec95a000271ed956ef25292a9`；zip 2,413,371 字节 SHA-256 `1454052d3daf38ed43301cb05daf76d816754a488ebe67b764dc51027d3acc84`（测试包，不发布）。
- 快照：**#50627122947**（commit `09845c0`，最终文案）**success**，**27 屏**；`14-settings-library.png` 验证「合并同名歌曲」默认开启 + 提示「默认开启」；`12-search.png` 验证新 `LibrarySearchBar`（搜索「许嵩」正常显示 11 条/曲库 18 首）；`24-lyric-search.png` 综合排序/时长保留；LX 烟测 17/17、晴天 27 条 3989ms、qs 320k m4a 7122ms `isPlaying=true` `error=""`。
  - 之前 #50626056928（6fd016a）也 27 屏成功，但设置提示仍写「默认关闭」→ 已改文案并重跑（本表为最终 #50627122947）。
- 真机待验（需装 2.3.7）：
  1. 播放已下载歌曲 → 换歌词/改偏移 → 等自动同步 → 云端名单的 `lyrics/lyricOffsets` 不应出现该 songId；同步日志 `lyr/off` 数不包含设备歌；另一台设备改该歌账号行后，已下载设备本地词/偏移不变。
  2. 云盘在线歌曲（未下载）改词/偏移 → 仍进共享名单并同步；收藏已下载歌曲仍同步。
  3. 下载一首已有账号歌词/偏移的云盘歌 → 设备层保留词/偏移，之后账号远端变化不覆盖。
  4. 新装/未保存设置用户：设置里「合并同名歌曲」默认开；已保存 false 的用户仍保持关。
- 未做：A 整理文件夹、上传/查重；PC 评论/流式/倍速/可视化等；不发布。

## 3. 改动文件（2.3.7）

- `Sources/AppModel+Local.swift`：`deviceOwnedLyricIDs`、`accountSyncLyrics`、`accountSyncOffsets`。
- `Sources/AppModel+Lyrics.swift`：`shouldMirrorDeviceLyric` 恒 false；`offset(for:)` 设备不回退账号。
- `Sources/AppModel+Sync.swift`：3 处 local state 用过滤后的账号行；`applyMergedSyncResult` 过滤设备 id；`syncNow` 前迁移设备层。
- `Sources/Models.swift`：`mergeSameName` 默认 true（含 decode fallback）。
- `Tests/LogicTests.swift`：`AppSettingsDefaultTests`（45 tests）。
- `AppModel.swift` 版本 2.3.7 (52)；`project.yml`；workflow 版本 assert。
- 2.3.6 文件见 `docs/VERIFICATION-2.3.6.md`。

## 4. 三端同步口径回执（给 PC / Android）

- 已对齐：设备歌曲（下载/本地导入/在线试听）歌词/偏移/chosen 只设备层；账号同步本地行/远端行均过滤；收藏跟账号；下载只补空迁移；`mergeSameName` 默认 true，显式 false 保留；整理后缀规则同 Android 9.19.11 / PC；9277 无特判。
- Android 9.19.11 真机：pinyin 搜 daojiangxing 唯一「盗将行」；dd 搜 `297455656`；9277 正常；曲库 668；单测 4/4。
- Android 9.19.12（1033，4,822,845 B，SHA-256 `C3D08066D7005083E0ECA051A4D73F771AE4D73E02D18D01499D5C83401BE860`）也已完成设备歌曲隔离并真机验证：设备 524631 加 offset → device `.off=500`、account `.off` 无、dirty=false；换歌词只改 device chosen；远端含设备 id 行不覆盖设备层；上传共享 60 lyrics/15 offsets 不含 524631/423831/925091/local:；收藏仍账号、mergeSameName 默认 true、schema 未改。iOS 2.3.7 的实现与本条一致（本地/上传 state + applyRemote 过滤、设备只读设备层、只补空迁移）；待用户真机复测。
- iOS 2.3.7 待用户装真机验证上面 1–4；不发布 / 不改 schema。
