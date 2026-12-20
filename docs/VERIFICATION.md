# 验证记录 · 云盘音乐 iOS 2.0.0

- 日期：2026-12-20（Asia/Shanghai）
- 仓库：https://github.com/favorite-s/cloudmusic-ios （`main` 分支，public）
- 代码提交：`46e20943c459462288a67a6953d075b9a19828ec`（`main`；最终构建/截图即此提交，之后的文档与截图提交不改代码）
- 目标：iPhone / iOS 16.0+，版本 **2.0.0 (20)**，Bundle ID `com.yunpanyinyue.cloudmusic`

> 结论先说：**云构建、31 项逻辑/加密单测、19 张模拟器界面截图全部通过**；未签名 IPA 已产出并校验结构。
> **没有**在真实 iPhone 上签名安装，也没有用真实天翼云盘账号跑「登录 → 扫描 → 播放 → 上传云同步 → 手动下载」全链路 —— 这几步需要你的证书与同一 IP 下的网页登录会话，见第 4 节手动验收清单。

## 1. 云构建（GitHub Actions）

- Workflow：`.github/workflows/build.yml`（push `main` 自动触发）
- 运行：**#50574897789** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50574897789
- 结果：**success**（2026-12-20 11:20 UTC 左右完成）
- 环境：GitHub 托管 `macos-15` runner，Xcode 16.4，iPhoneOS 18.5 SDK，Swift 5 模式，Release `-sdk iphoneos`（arm64）
- 构建命令：

  ```bash
  xcodegen generate
  xcodebuild -project CloudMusic.xcodeproj -scheme CloudMusic -configuration Release \
    -sdk iphoneos -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
  xcodebuild test -project CloudMusic.xcodeproj -scheme LogicTests \
    -destination 'platform=macOS' -derivedDataPath build-tests \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
  ```

- 产物（Artifact `CloudMusic-unsigned-ipa`，ID `17345126459`）：
  - `CloudMusic-2.0.0-unsigned.ipa`：**1,924,086 字节**
  - SHA-256：`a7291667eab99839121e88c3bd0053e339cc413733b4a517d7b3a6f4eedb7870`
  - 原始 artifact zip：`CloudMusic-2.0.0-ipa.zip`，1,913,925 字节，SHA-256 `ad518a551aeff0aedb100e03f2e478e47dfedea0937ddedf9cb836ddd0211635`
- IPA 结构校验（本地 Python zipfile + plistlib）：
  - `Payload/CloudMusic.app/`：`CloudMusic`（可执行文件 4,995,416 字节）、`Info.plist`、`Assets.car`、`AppIcon60x60@2x.png`、`PkgInfo`
  - `CFBundleIdentifier = com.yunpanyinyue.cloudmusic`
  - `CFBundleShortVersionString = 2.0.0`，`CFBundleVersion = 20`
  - `MinimumOSVersion = 16.0`，`UIBackgroundModes = [audio]`
  - `UIFileSharingEnabled = true`，`LSSupportsOpeningDocumentsInPlace = true`
  - `NSAppTransportSecurity`: `NSAllowsArbitraryLoads = true`、`NSAllowsArbitraryLoadsInWebContent = true`
  - 显示名 `云盘音乐`（Info.plist 实际字符串 `\u4e91\u76d8\u97f3\u4e50`）
  - **未签名**：zip 中无 `_CodeSignature/`、无 `embedded.mobileprovision`（供你自备证书签名）
- 编译警告：无 Swift 编译警告（仅 xcodebuild 的 destination / AppIntents 提示）。

## 2. 逻辑 / 加密单测（31 / 31 通过）

`LogicTests`（macOS 直接运行，不需模拟器），2026-12-20 11:10 UTC 的 run 日志：

```
Executed 31 tests, with 0 failures (0 unexpected)
** TEST SUCCEEDED **
```

| 测试套件 | 数量 | 覆盖 |
|---|---:|---|
| `CryptoSupportTests` | 4 | MD5 / HMAC-SHA1 标准向量；AES-128-ECB/PKCS7 与 Node crypto 对照向量；RSA SPKI → PKCS1 公钥解析 + RSA-PKCS1 加密（两次 256B 密文不同）；文件名百分号编码/解码 |
| `NameLogicTests` | 9 | `[mqms2]`、`(1)` 清理；`歌手 - 歌名` / 倒序序号纠正；版本词 `versionBase`；非音乐过滤；同名合并开/关；体积 <0.5MB 自动合并且收藏优先；4 种排序（默认/歌名/歌手/大小） |
| `LyricsLogicTests` | 3 | 多时间标签、`[offset:]`、空行、排序；`index(at:)`；扫光进度；可用性判断 |
| `SyncLogicTests` | 15 | v2 合并：收藏墓碑、重收藏胜出、相同时间删除优先；远端新增不被 dirty 覆盖；仅本地歌词仍上传；无变更不上传；远端较新歌词生效；同时间内容不同本地新；无远端文件上传；legacy 强制上传；删除/恢复/相同时间删除优先；legacy `list` 字段 + 旧 `fileName` 别名；文件名匹配；删除查找 |

> 说明：RSA/AES/HMAC 的向量与 Node 24 crypto 独立生成（`openssl`/`crypto` 对照），AES 用例与本次上传签章所用的同一 `CryptoSupport.aesECBEncrypt`。上传接口的端到端调用需要真实同 IP 登录态，无法在 CI 内跑。

## 3. 模拟器 UI 走查（19 张截图）

- Workflow：`.github/workflows/ui-snapshots.yml`（手动 `workflow_dispatch`；只在模拟器里用 `-uiDemo` 注入演示数据，不连云盘、不动真实账号）
- 运行：**#50574904666** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50574904666
- 结果：**success**；设备：iPhone 模拟器（1179×2556）、iOS 18.5 runtime；19 张截图全部采集并上传
- 截图存放在 `docs/screenshots/`（640px 宽 JPEG；交付文件夹里另附原始 PNG）：
  `00-welcome`、`01-main`、`02-favorites`、`03-player`、`04-lyrics`、`05-settings`、`06-settings-light`、`07-drawer`、`08-light-player`、`09-support`、`10-downloaded`、`11-deleted`、`12-search`、`13-login`、`14-settings-library`、`15-settings-cache`、`16-settings-sync`、`17-settings-diagnostics`、`18-settings-about`
- 页面走查覆盖：
  - 欢迎页 / 登录页（真实 `https://cloud.189.cn/web/login` 加载，登录 iframe 适配与滑块触摸桥） / 主界面深色 / 我喜欢的 / 正在播放封面页 / 歌词页 / 设置（深+浅）/ 抽屉 / 浅色正在播放 / 打赏弹窗 / 已下载 / 已删除 / 搜索 / 设置各分段
- 说明：`-uiDemo` 的封面是运行时生成的抽象渐变、歌词为“演示占位歌词”（非真实歌词）；演示下载文件为占位文件，仅用于让「已下载」「缓存统计」有内容可看。正常登录使用时这些都不是演示数据。
- 模拟器走查确认了布局在 iPhone 尺寸下无溢出/遮挡，深色与浅色、长列表、歌词居中、设置滚动锚点、抽屉、弹窗、搜索、空状态与字体层级都正常；期间无崩溃（19 次重启 App 均成功）。
- 登录页：见下方 3.1 的实测记录（如果脚本适配未生效，会以 `13-login` 截图与 `diag.log` 为准，并在交付前说明）。

### 3.1 登录页走查记录

- 首次试跑（run #50571893271）：欢迎页正常；登录页加载成功，但旧版 `login_fix.js` 只按 `#udb_login` 找 iframe 且路径判断写死 `/web/login`，实际页面是 `/web/login.html`，导致整页桌面登录页缩得很小。
- 中途调试（run #50573358544）：确认 `udb_login` iframe 存在（src 为 `cloud.189.cn/api/portal/loginUrl.action?...`）；改 JS 隐藏父页面时 `backdrop` 生效但受站点布局/z-index 影响仍显示桌面页 —— 放弃改 DOM 的思路。
- **最终方案（run #50574904666，`13-login.png`）**：保留登录页原样（仅在 `open.e.189.cn` iframe 内注入滑块 touch→mouse 桥接），用原生 `WKWebView.pageZoom = 2.0` 放大 + `scrollIntoView({block:'start', inline:'start'})` 对齐到 `udb_login` iframe。截图（`13-login.png`）确认：页面标题栏 / 提示条正常；二维码登录框完整显示（扫码登录、账号登录两个 tab、二维码、“30 天内自动登录”、帮助），不再被横向裁切；右下角有「适应屏幕 / 放大登录框」切换按钮，也支持双指缩放。诊断行（仅 `-uiDemo` 显示）为 `zoom:1, iw:490, frames:["udb_login|..."]`。
- 登录成功后的真实流程（扫码/短信/滑块 → Cookie → `getUserBriefInfo` → 自动进入曲库 → 扫描 → 同步）需要在真机/可交互环境完成；本机因云盘 Cookie 绑定 IP（`check ip error - curIp=…, cookiesIp=…`）无法复用已有电脑/手机登录态。**滑块触摸桥与真实登录成功后的自动跳转尚未实测。**
- 自动登录判断设计：WKWebView Cookie 含 `COOKIE_LOGIN_USER` + 登录 iframe 消失（或父页面跳到主页面）→ `getUserBriefInfo` 验证 → 进曲库；另有 1.8 秒轮询兜底，用户也可点右上角「读取登录状态」手动触发。

## 4. 需要你在真机确认的清单

1. 用你的证书签 `CloudMusic-2.0.0-unsigned.ipa` → 安装 → 打开 → 欢迎页 → 登录天翼云盘（滑块能按住拖动；登录成功自动进曲库并开始扫描）。
2. 曲库：应能扫出与手机/电脑同一账号相同的曲目（手机版当前约 669 首 / 原始 1131 首，以实际云盘为准）。默认「同名合并」关闭；开/关切换应与手机/电脑规则一致。
3. 播放：点歌出声、切歌、暂停/继续、暂停时上一首/下一首自动播放、暂停时拖/点进度条自动播放、顺序/随机/单曲循环、后台与锁屏控制、重开 App 恢复断点（不自动播放）。
4. 歌词：自动匹配、换歌词、编辑歌词、±0.5s 偏移（点中间归零）、6 色色卡、点歌词跳转、切深浅色不重载。
5. 收藏同步：收藏/取消收藏 0.7s 后看设置 → 云同步状态与最新名单名；电脑/手机应能读到同一份 `云盘音乐收藏名单-*.json`；反向在手机改收藏/歌词/偏移/删除，iOS 切前台或手动同步后应合并生效。
6. 删除/恢复：从曲库删除 → 已删除 → 恢复；同步到另一台设备。
7. 下载/缓存：下载可暂停续传；「文件」App → 云盘音乐 → 云盘音乐下载 里能看到文件；已下载可离线播放；自动缓存上限/清理与统计。
8. 设置里的 5 类清理、缓存上限 10–4096、导出诊断日志、打赏弹窗。
9. 退出登录 / 重新登录同账号：收藏等从云盘恢复、账号缓存复用；换账号互不可见。
10. 如异常：设置 → 诊断与日志 → 详细日志 → 复现 → 导出诊断日志。

## 5. 验证边界（如实说明）

- 已实测：Release 云构建、31 项纯逻辑/加密向量单测、iOS 模拟器 19 屏 UI 与登录页加载、IPA 结构/Info.plist/未签名检查、AES/HMAC/MD5/RSA 算法对照向量。
- 未实测（需要你的签名与账号/真机）：真实登录认证成功、扫码/短信/滑块、云盘列表扫描、取直链、AVPlayer 真机出声与后台/锁屏、实际云端上传/删除名单、下载到「文件」、后台缓存滚动、真实 669 首曲库上的体验与性能。
- 这些路径按 Android 9.17.0 / PC 1.0.0 的接口与协议移植；`SyncLogic.merge`、上传加密、LRC、命名/合并规则都有单测对照。首次真机若发现问题，导出诊断日志即可定位。
- 已知限制（未移植）：自动联网纠正歌名/歌手（NameFix/内嵌标签）、桌面歌词/窗口拉伸、自定义下载目录、Cookie 导入入口；详见 README「已知限制」。

## 6. 复现

```powershell
# 本机 Windows 上只做源码编辑；构建/截图均通过 GitHub Actions：
# 1) push 到 main 触发 build.yml
# 2) 手动触发 ui-snapshots.yml
# 或在 macOS：
brew install xcodegen && xcodegen generate
xcodebuild -project CloudMusic.xcodeproj -scheme LogicTests \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test
xcodebuild -project CloudMusic.xcodeproj -scheme CloudMusic \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```
