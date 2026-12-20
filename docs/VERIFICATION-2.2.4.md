# 验证记录 · 云盘音乐 iOS 2.2.4（同步对拍收尾：上传前重读合并 + 当前歌词/偏移即时刷新）

- 日期：2026-12-20（Asia/Shanghai）
- 仓库：https://github.com/favorite-s/cloudmusic-ios ；tag `v2.2.4`
- 代码提交：`ace046ccd616e1180ce156dbed99655298acee1a`（再之后只有文档 / 截图）
- 版本：**2.2.4 (44)**；Bundle ID `com.yunpanyinyue.cloudmusic`；iOS 16.0+
- 上一版：2.2.3（左右滑 / 左缘返回 / 设置与滚动性能）见 [`VERIFICATION-2.2.3.md`](VERIFICATION-2.2.3.md)；2.2.2（per-song 三端统一 / 同步提示开关 / 锁屏歌词）见 [`VERIFICATION-2.2.2.md`](VERIFICATION-2.2.2.md)。
- 同步以 **PC 会话（session-fc04ea8b…）为基准**（用户指定）；本轮按 PC 的最终 two-point 对拍补齐，**不改共享 schema / 不改既有口径**。

## 0. PC 最终确认后要求再核对的两点

1. **上传前重新读最新**：上传歌词 / 偏移前重新列云盘 + 读取最新共享文件，按 id 再合并本机与最新远端；若同步期间 latest 变化则重试合并（PC `#uploadItems` 已如此）。避免用第一次读到的旧 extras 覆盖其它设备新改动。
2. **应用远端较新歌词 / 偏移后立刻刷新当前播放**：写回账号层后立刻重读当前歌词 + 当前歌 offset（设备层不动）；不能只在切歌时才取。

并要求确认：按歌 offset 读写都走 `lyrics.song.id`；`local:` 不写共享；无 chosen 删除墓碑保持现状。

## 1. 云构建

- 运行：**#50596567031** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50596567031
- 结果：**success**；**36/36 单测**通过
- Artifact `CloudMusic-unsigned-ipa`（ID `17354270611`）：
  - `CloudMusic-2.2.4-unsigned.ipa`：**2,123,700 字节**
  - SHA-256：`23a540e49db255e59a314a5d783695cbdc34fb59faba5ea6cc5a6751f778ad3c`
  - `CloudMusic-2.2.4-ipa.zip`：2,114,269 字节；SHA-256 `1a2ddf282ec74b2bd7418e35375edf7a1a9a2a13f9144d0ce276d0ce1dd1e29a`
- Artifact `CloudMusic-build-logs`（ID `17354021746`）。
- 2.2.4 仅改同步状态机 / 当前歌词重载 + 版本号；App 内 UI 与 2.2.3 相同。

## 2. 上传前重新读最新 + 再合并（2.2.4 新增）

- 新 helper：`latestSyncCandidate(_:)`（统一选 latest / candidates）；`applyMergedSyncResult(_:)`（应用 merge 结果 + 只做必要刷新；首轮与每次重读合并共用）。
- `syncNow` 流程（`result.needsUpload` 为真时）：
  1. 首轮：list → latest → download → merge → `applyMergedSyncResult(result)`；
  2. **上传前循环（≤3 轮）**：
     - `listRootFilesAll()` 重新列根目录 → 选 latest / candidates；
     - 与 `mergedLatest` 比较 `id` + `name`（同一文件 = 未变 → break，进入上传）；
     - 变了（新名单出现 / 旧名单消失）→ `downloadFileData` 最新名单 → 解析 → 与**当前本机**（含首轮 merge 结果与期间用户改动）做 `SyncLogic.merge` → `applyMergedSyncResult` → `result = 新结果`、`latest = freshLatest`、`candidates = fresh`；若仍 `needsUpload` 且未达 3 轮，继续重读（若又变继续合并）；
  3. 循环结束：
     - `result.needsUpload` 仍真 → 以**最后一次合并后的本机状态**构建 uploadFile 上传；上传后校验新名单出现；删除旧名单用**最后一次 fresh candidates**（不含上传期间别端新建的名单）；`snapshotChangedAt` 在循环后取，期间本机改动则上传后仍 dirty + `syncAgain`；
     - 重读合并后 `needsUpload` 变假 → 走 no-upload 分支（不写空包；`latest` = 最新；若期间本机又改则 `dirty=true` + `syncAgain` 排下一轮）；
  4. 日志新增 `sync pre-upload re-read <file> fav=… lyr=… off=… del=…`；不新增任何 JSON 字段。
- 结果：在 first-read 到真正上传之间其它设备新增的收藏 / 墓碑 / 歌词 / 偏移会在上传前被再合并，不会被旧 extras 覆盖；重读后 latest 又变则继续合并（最多 3 轮；与 PC 同口径）。
- 残余窗口：最后一次重读后到 PUT 完成之间仍可能有并发写入（云盘无 CAS / 条件写）；与 PC 一样是 best-effort，不是事务保证。

## 3. 远端较新歌词 / 偏移 → 当前播放立即刷新（已有 + 加强）

- `applyMergedSyncResult`（首轮与每次 pre-upload re-read 共用）：
  - 写回 `favorites / favoriteRemoved / deletedEvents / chosenLyrics / lyricOffsets` 并持久化；
  - 仅显示相关变化才 `rebuildDisplay()`（2.2.3 性能规则保留）；
  - `lyricsChanged || offsetsChanged` → **立即 `reloadCurrentLyricsFromStore()`**（不是等切歌）；
  - 当前歌被远端删除 → `stopPlayback`。
- `reloadCurrentLyricsFromStore` 重写：
  - `lyricOffsetMs = offset(for: cur)`；
  - 账号歌：chosen → 缓存；设备歌：device chosen → device auto（账号层不覆盖设备层）；
  - 无论是否有新 chosen/缓存（例如远端只改了 offset），结尾都 `updateCurrentLine(force: true)` → 重算当前句；`updateCurrentLine` 内 `updateNowPlayingInfo()` 立即刷新锁屏 / 通知中心当前歌词。
- 因此：远端同步回包（或 pre-upload re-read 合并）后，当前播放页歌词、底栏扫光歌词、当前句、`lyricOffsetMs`、锁屏/通知中心第二行都会**当场更新**，无需切歌；设备层歌曲继续只读设备层（账号层不动设备层）。
- 已在 2.2.2 就有的即时刷新逻辑保留并强化（仅 offset 变化的旧边界也覆盖）。
- 确认逐项：offset 读写均 `lyrics.song.id` / `currentSong.id`（`offset(for:)` / `[song.id]`）；`local:` 永不写共享；无 chosen 删除墓碑；tie `updatedAt` 相同本机优先；仅当前账号云盘库含 id 镜像；±500 / ±30000 / pos+offset / 归零写 0 记录——均未改。

## 4. 模拟器 UI 走查（25 屏）

- Workflow：`.github/workflows/ui-snapshots.yml`；运行：**#50596740850** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50596740850
- 状态：**success**（25 张截图 + 7 个 debug 证据）；断言 `version=2.2.4`。
- App 内 UI 与 2.2.3 完全相同（本轮只改同步 / 歌词重载，无界面改动）；25 屏含设置页 LazyVStack / 同步提示弹窗 / 歌词搜索卡片 / 本地音乐 / 锁屏无关的 App 内页面。
- 烟测：`/status` 2.2.4、`/songs`、`/action/play`、`/screenshot.png` 通过。

## 5. 真机复测清单（装 2.2.4 后）

1. `/status` 应 `version=2.2.4`, `build=44`；数据保留。
2. **上传前重读**（两台设备 A/B，同账号）：
   - A 点同步（或自动同步）同时 B 修改歌词 / 偏移 / 收藏并上传；A 完成后检查云盘最新名单仍含 B 的新改动（不应被 A 的旧 extras 覆盖）。
   - `/logs` 应出现 `pre-upload re-read`（说明确实重读并合并）；若 latest 未被改则无该行；无新增字段。
   - 若 A 合并后不需要上传，应看到 `no upload needed`（不出现空 upload）。
3. **远端较新立即刷新**：
   - A 正在播放某首云盘歌（显示歌词页 / 底栏 / 锁屏）；B 给该歌选一版新歌词或调 offset 并上传；A 等一次 sync 成功（或手动同步）后，**不切歌**：当前歌词 / 当前句 / 底栏扫光 / offset 数值 / 锁屏第二行应立即变动。
   - 若 A 正在播的是已下载 / 本机导入设备歌：账号远端较新不应覆盖设备歌词 / 设备 offset（设备层不动）。
4. 回归：2.2.3 左右滑 tab / 左缘右滑 / 设置与滚动；2.2.2 per-song / 同步提示开关 / 锁屏歌词；2.2.1 手势 / 封面旋转 / 歌词滚动 / 搜索卡片；2.2.0 本地音乐 / 导入 / 已下载 / 设备歌词 / 账号库。
5. 异常：`/status.sync`、`/logs`（`sync start` / `remote file` / `pre-upload re-read` / `upload ok` / `no upload needed` / `cancelled (ignored…)`）；设置 → 诊断与日志。

## 6. 验证边界

- **已实测**：2.2.4 构建 success；36/36 单测；25 屏模拟器截图；在线调试烟测；代码级逐路径审查（首轮 merge / pre-upload 循环 / no-upload 分支 / dirty 与 syncAgain / `reloadCurrentLyricsFromStore` / 设备层隔离）。
- **未实测（需真机 / 双端）**：真实双设备并发写入下“重读合并→上传”的窗口（无多端自动化竞态测试；按 PC 同算法实现，残余窗口不可消除）；当前歌词 / offset 远端更新后真机不切歌的即时刷新（代码路径 + 现有单测；无 UI 自动化触摸）；设备层不被覆盖的真机验证；同步后锁屏歌词刷新。
- 未新增同步字段 / 未改协议；tie=local、无 chosen 墓碑、仅当前库镜像、±30000、归零 0 均未变（见 §3）。
- 2.2.4 的 25 屏来自 run #50596740850；`24-lyric-search` 仍为固定演示结果。
