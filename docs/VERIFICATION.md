# 验证记录 · 云盘音乐 iOS 2.0.1

- 日期：2026-12-20（Asia/Shanghai）
- 仓库：https://github.com/favorite-s/cloudmusic-ios （`main`，public；tag `v2.0.1`）
- 代码提交：`833a987497a4378e0ca6fd51276441e3adc3ba71`（之后的文档 / 截图提交不改代码）
- 目标：iPhone / iOS 16.0+，版本 **2.0.1 (21)**，Bundle ID `com.yunpanyinyue.cloudmusic`
- 上一版 2.0.0 的验证记录见 git tag `v2.0.0`（commit `ae0e9a3`）。

> 结论：**云构建成功、31 项单测通过、21 张模拟器截图成功、在线调试 HTTP 接口在 CI 内从 runner 真实访问成功**（`/status`、`/songs`、`/logs`、`/screenshot.png`、`POST /action/play`）。
> **未**在真实 iPhone 上安装 / 用真实天翼云盘账号确认 2.0.1 的「真实扫描边扫边出」与「真机局域网在线调试」（含本地网络权限弹窗）——需要你装上新 IPA 后确认，见第 5 节。

## 1. 云构建（GitHub Actions）

- Workflow：`.github/workflows/build.yml`
- 运行：**#50577296365** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50577296365
- 结果：**success**（2026-12-20 11:44 UTC 左右）
- 环境：`macos-15` runner，Xcode 16.4，iPhoneOS 18.5 SDK，Release `-sdk iphoneos`（arm64），`CODE_SIGNING_ALLOWED=NO`
- 产物（Artifact `CloudMusic-unsigned-ipa`，ID `17345199430`）：
  - `CloudMusic-2.0.1-unsigned.ipa`：**1,987,825 字节**
  - SHA-256：`9f96b2dd93bcd0b6a50d19fe72f09ac0733cb5646b4c76c90d76f877c6f3d8fb`
  - 原始 artifact zip：`CloudMusic-2.0.1-ipa.zip`，1,977,836 字节，SHA-256 `c4a30594cfe292510c89a5e35efcd606e9ddc32269e74bf6214d2164142b1122`
- IPA 结构校验（本地 zipfile + plistlib）：
  - `CFBundleIdentifier = com.yunpanyinyue.cloudmusic`；`CFBundleShortVersionString = 2.0.1`；`CFBundleVersion = 21`；`MinimumOSVersion = 16.0`
  - `UIBackgroundModes = [audio]`；`UIFileSharingEnabled = true`
  - `NSLocalNetworkUsageDescription` 存在；`NSBonjourServices = ['_cloudmusic._tcp']`（在线调试）
  - **未签名**：无 `_CodeSignature/`、无 `embedded.mobileprovision`
- 编译：成功（无 Swift 编译错误）；上传 `CloudMusic-build-logs` 成功。

## 2. 逻辑 / 加密单测（31 / 31 通过）

`LogicTests`（macOS 直接运行，不需模拟器）：

```
Executed 31 tests, with 0 failures (0 unexpected)
** TEST SUCCEEDED **
```

| 测试套件 | 数量 | 覆盖 |
|---|---:|---|
| `CryptoSupportTests` | 4 | MD5 / HMAC-SHA1 向量；AES-128-ECB/PKCS7 与 Node crypto 对照；RSA SPKI→PKCS1 + RSA 加密；百分号编解码 |
| `NameLogicTests` | 9 | 后缀清理、歌手/歌名拆分、版本词、非音乐、同名合并开关、0.5MB 容差与收藏优先、4 种排序 |
| `LyricsLogicTests` | 3 | 多时间标签 / offset / 空行 / 排序；当前行索引；扫光进度 |
| `SyncLogicTests` | 15 | v2 合并：收藏墓碑、重收藏、相同时间删除优先、远端新增、歌词/偏移、无变更不上传、legacy 字段、删除恢复、文件名匹配等 |

> 2.0.1 的扫描增量逻辑在 `AppModel`（依赖 UIKit/AVFoundation），不在 macOS 单测 target 里；通过模拟器 UI 走查 + 在线调试接口烟测 + 代码走查验证（见下）。纯逻辑与加密部分 31 项仍全部通过。

## 3. 模拟器 UI 走查 + 在线调试烟测

- Workflow：`.github/workflows/ui-snapshots.yml`（`workflow_dispatch`；`-uiDemo` 演示数据，不连云盘）
- 运行：**#50577420083** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50577420083
- 结果：**success**；21 张截图 + 7 个 debug 证据文件全部上传
- 产物：`CloudMusic-ui-screenshots`（ID `17346451606`，28.9MB）；`CloudMusic-ui-snapshot-logs`（ID `17346870047`）
- 截图：`docs/screenshots/`（640px JPEG，21 张）；原始 PNG 在交付目录 `screenshots/`。
  列表：`00-welcome`、`01-main`、`02-favorites`、`03-player`、`04-lyrics`、`05-settings`、`06-settings-light`、`07-drawer`、`08-light-player`、`09-support`、`10-downloaded`、`11-deleted`、`12-search`、`13-login`、`14-settings-library`、`15-settings-cache`、`16-settings-sync`、`17-settings-diagnostics`、`18-settings-about`、**`19-scanning`**、**`20-settings-debug`**。

### 3.1 `19-scanning.png`：扫描边扫边出 UI

- 演示「扫描中」状态：列表已有 9 行歌曲（本地音乐 9 / 我喜欢的 4），右上角按钮显示「扫描中」禁用态；
- 状态行显示 **「正在扫描… 已发现 9 首 · 37 个文件夹」**；
- 列表底部不显示“已显示全部”，保留「轻点歌曲播放…」提示；
- 说明 UI 在 `isScanning=true` 且 `songs` 只有部分结果时能正常显示实时列表；空列表时仍显示「正在扫描云盘… / 已发现 N 首 · M 个文件夹 / 发现的歌曲会实时出现在列表里」占位（我喜欢的空列表也同样显示扫描占位）。
- 真实扫描时 `scan()` 会在每处理完一个文件夹结果后更新 `songs = 已发现列表; rebuildDisplay()`（见 `Sources/AppModel+Library.swift`），因此会像演示截图一样边扫边出。

### 3.2 `20-settings-debug.png`：在线调试卡片

- 显示「在线调试」卡片：开关、**运行中**、端口 8899、地址 **`http://192.168.64.14:8899`**（模拟器地址）、「复制地址」、接口提示、本地网络权限说明；
- 页面版本徽标为 `v2.0.1 (21)`，与关于卡片一致。

### 3.3 在线调试 HTTP 端到端烟测（CI runner → App）

App 启动参数：`-uiDemo -uiScreen settings -uiSettingsAnchor debug -uiDebugServer`；App 内 `NWListener` 监听 8899；runner 直接访问 `127.0.0.1:8899`。

实际输出（run 日志）：

```
status: 云盘音乐 2.0.1 build 21 auth= loggedIn songs= 20 scan= 20
        debug= {'address': 'http://192.168.64.14:8899', 'isRunning': True, 'isStarting': False, 'lastError': '', 'port': 8899}
songs: 3 / 20 ['demo-01', 'demo-02', 'demo-03']
play action: {'action': 'play', 'artist': '许嵩', 'id': 'demo-01', 'ok': True, 'title': '摄影艺术'}
after play: {'artist': '许嵩', 'id': 'demo-01', ... 'title': '摄影艺术'} isPlaying= False
remote screenshot bytes: 787816 png= True
DEBUG_SMOKE_OK
```

- `GET /status` → JSON 正确，`version=2.0.1`、`build=21`、`auth.state=loggedIn`、`library.songs=20`、`debugServer.isRunning=true`；
- `GET /songs?scope=all&limit=3` → `count=3 / total=20`，`demo-01/02/03` 字段完整（title/artist/rawName/size/favorite/downloaded/current）；
- `GET /logs?tail=12` → 返回 `[debug] server ready http://192.168.64.14:8899 port=8899`；
- `GET /screenshot.png` → 787,816 字节，PNG 签名正确（保存即 `docs/debug-smoke/remote-screenshot.png`，是“在线调试”设置页的远程截屏）；
- `POST /action/play?id=demo-01` → 返回 `ok:true, artist:许嵩, title:摄影艺术`；2 秒后 `/status` 的 `playback.current` 已切到 `demo-01`、`currentLine` 已随歌词更新。
- **说明**：`-uiDemo` 没有真实天翼云盘登录态；`playSong` 解析直链失败后走了真实 App 的「登录状态已失效」分支（`authState=loggedOut`），所以烟测里的“after play”状态不是真实播放验证。真实设备上用 `/action/play` 播放需要有效登录态；这一步要真机确认。`action-play.json` / `status.json` / `songs.json` / `logs.txt` / `remote-screenshot.png` 已复制到 `docs/debug-smoke/`。`status-after-play.json` 等原始文件留在 Actions 截图 artifact。
- 未在 CI 中调用的接口：`/`、`/session`、`POST /action/scan`、`/action/sync`、`/action/pause|resume|toggle|next|prev|seek`（路由与返回代码已实现；真机验收清单里逐项确认）。

## 4. 2.0.1 代码改动摘要

### 扫描边扫边出（`Sources/AppModel+Library.swift`）

- 扫描开始：`scanBackupSongs = songs; songs = []; rebuildDisplay()` → 旧列表清空并进入扫描态；
- 每处理完一个文件夹的结果（最多 4 个并发为一组，逐个结果处理）：把通过扩展名 / 2–150MB 过滤的文件加入 `found`，**立刻** `songs = foundOrder.compactMap { found[$0] }; rebuildDisplay()`；同时更新 `scanFound / scanFolders / scanPages / scanMessage`；
- 扫描失败：`songs = scanBackupSongs; rebuildDisplay()`，不写 `library.json`，提示「扫描未完整…已恢复原曲库」；
- 完成：`songs = ordered`、`StoreIO.save(songs, to: AppPaths.library)`、原有清理当前歌曲 / 定位 / 同步逻辑不变；
- 并发安全：`logout()` 增加 `scanGeneration &+= 1` 并清空快照；`handleSessionExpired()` 若正在扫描则中止、恢复旧曲库、置 `scanFailed` 提示；`scan()` 在结果循环与组后检查 generation；
- 我喜欢的空列表在 `isScanning` 时也显示扫描占位，而不是“还没有收藏”。

### 在线调试（`Sources/DebugServer.swift`、`Sources/UI/SettingsView.swift`、`AppModel.swift`、`Models.swift`、`project.yml`）

- `DebugServer`（`ObservableObject` + `NWListener`，端口 `8899`，TCP；非 demo 时广告 Bonjour `_cloudmusic._tcp`）；支持 HTTP/1.1 解析、查询参数、CORS、`Connection: close`、12s 连接超时；
- `GET`：`/`（帮助）、`/status`、`/songs`、`/logs`、`/session`、`/screenshot.png`；
- `POST`：`/action/scan`、`/action/sync`、`/action/play?id=`、`/action/pause`、`/action/resume`、`/action/toggle`、`/action/next`、`/action/prev`、`/action/seek?seconds=`；
- 设置新增「在线调试」卡片（开关、运行状态、地址、复制地址、刷新地址、接口提示、权限提示），默认开（`AppSettings.debugServerEnabled = true`，旧设置文件缺字段默认 true）；
- `bootstrap` 启动服务（demo 除外）；`settingsChanged` 即时启停；`onAppBecameActive` 重新启动；`DemoSupport -uiDebugServer` 才在 demo 启动（避免截图时弹权限）；
- `Info.plist`：`NSLocalNetworkUsageDescription`、`NSBonjourServices [_cloudmusic._tcp]`；
- 不返回 Cookie 值、密码、完整直链；动作写 `[debug]` 诊断日志；文档 `docs/ONLINE-DEBUG.md`。

### 版本

- 2.0.0 (20) → **2.0.1 (21)**：`project.yml`、`AppModel.appVersion/appBuild`、README / 使用说明 / 验证记录 / 截图 / IPA 文件名同步更新。旧 `v2.0.0` tag 与交付目录保留。

## 5. 需要你真机确认的清单（2.0.1）

1. **安装**：用你的证书签 `CloudMusic-2.0.1-unsigned.ipa`，覆盖安装到现有 2.0.0 上（同 Bundle ID，数据保留；不要先卸载）。首次打开可能会弹 **「本地网络」权限**，请点**允许**。
2. **在线调试**：设置 → 在线调试，确认显示 **运行中** 与地址 `http://192.168.x.x:8899`。电脑（同一 Wi-Fi）执行：
   ```bash
   curl http://192.168.x.x:8899/status
   curl -o shot.png http://192.168.x.x:8899/screenshot.png
   curl 'http://192.168.x.x:8899/logs?tail=100'
   ```
   若打不开：确认手机和电脑同一 Wi-Fi、App 在前台、卡片「运行中」；检查 系统设置 → 隐私与安全性 → 本地网络 → 云盘音乐；或先试手机热点。公共 Wi-Fi 不建议开。不用时在设置里关闭。
3. **边扫边出（真实账号）**：
   - 在本地音乐点右上角「扫描」→ 观察列表是否**边扫边出现歌曲**、顶部是否显示「正在扫描… 已发现 N 首 · M 个文件夹」、按钮是否为「扫描中」；
   - 同时电脑上 `curl .../status`（或 `/songs?scope=all&limit=5`）观察 `scan.isScanning / scan.found / library.songs` 是否随扫描增长（可用 `docs/ONLINE-DEBUG.md` 的 while 循环）；这只读状态，不会打断扫描；
   - 等扫描完成，核对曲库总数 / 收藏命中是否与之前 / 手机 / 电脑一致；
   - 故意断网或等一页失败：列表应恢复为扫描前的旧曲库，并提示「扫描未完整…已恢复原曲库」，旧 `library.json` 不被半截数据覆盖（如失败后点扫描可重来）。
   - 也测试：扫描进行中点一首已出现的歌 / 收藏 / 切换页面 / 切到「我喜欢的」；扫描中退出登录或登录过期后重新登录，确认不会残留半截列表。
4. **远程动作（真实账号）**：`curl -X POST .../action/scan`、`.../action/sync`、`.../action/play?id=<歌曲ID>`（ID 从 `/songs` 取）、`/action/pause`、`/action/resume`、`/action/seek?seconds=30`；观察 `/status` 的 `scan`、`sync`、`playback` 变化与 App 界面 / 声音。真实播放需要有效登录态。
5. **2.0.0 原有验收项**（登录 / 取直链播放 / 歌词 / 收藏·歌词·偏移·删除同步 / 下载缓存 / 设置 / 诊断日志 / 登录过期）继续按上一版清单确认；2.0.1 未改这些代码路径，除 `handleSessionExpired` 相关边界与设置新增字段。

## 6. 验证边界（如实说明）

- **已实测**：Release 云构建；31/31 单测；21 屏模拟器 UI（含 19-scanning、20-settings-debug、13-login）；**模拟器内** App 的 HTTP 服务从 runner 通过 127.0.0.1:8899 真实访问（status/songs/logs/screenshot/action）；IPA 结构、2.0.1/21、本地网络描述、Bonjour、未签名校验。
- **未实测**：真实 iPhone 签名安装 / 本地网络权限弹窗 / 局域网（Wi-Fi）访问；真实天翼云盘账号下的边扫边出、扫描失败回滚、登录→播放→同步→下载全链路；`/action/play` 的真实出声。原因：无真机 / 无可复用同 IP 登录态（云盘 Cookie 绑定 IP）。
- 演示模式（`-uiDemo`）没有真实账号：`/action/play` 会走登录失效分支；不要把它当真实播放结果。`docs/debug-smoke/` 中保留的是 play 前的 status / songs / logs / remote screenshot 与 action-play 返回。
- 在线调试接口没有鉴权，仅限局域网 + 默认开 + 可在设置关闭；**不要在不信任的 Wi-Fi 下开启**；不暴露 Cookie 值 / 密码 / 完整下载地址。

## 7. 复现

```powershell
# Windows 源码编辑；构建与截图在 GitHub Actions
# push main → build.yml；手动 dispatch ui-snapshots.yml
# 或 macOS：
brew install xcodegen && xcodegen generate
xcodebuild test -project CloudMusic.xcodeproj -scheme LogicTests -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
xcodebuild -project CloudMusic.xcodeproj -scheme CloudMusic -configuration Release -sdk iphoneos \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```
