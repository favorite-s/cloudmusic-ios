# 验证记录 · 云盘音乐 iOS 2.0.2（真机在线调试发现 ATS 问题并修复）

- 日期：2026-12-20（Asia/Shanghai）
- 仓库：https://github.com/favorite-s/cloudmusic-ios （`main`，public；tag `v2.0.2`）
- 代码提交：`c8eb9a08a9335570d8e16058847ea7cd3ad83c1f`（之后的文档提交不改代码）
- 版本：**2.0.2 (22)**，Bundle ID `com.yunpanyinyue.cloudmusic`，iOS 16.0+
- 上一版 2.0.1 的构建 / 21 屏截图 / 在线调试烟测记录见 [`VERIFICATION.md`](VERIFICATION.md)；界面截图仍沿用 2.0.1（2.0.2 无界面改动）。

## 1. 怎么发现的（真机 + 在线调试）

真机安装 2.0.1 后，用 App 内「在线调试」地址 `http://192.168.8.121:8899` 从电脑（Windows，同一 Wi-Fi）直接读取状态，复现：

```
GET /status  （2.0.1, build 21, auth=loggedIn, 180****5606@189.cn）
  library: songs=1137, planLocal=744, favorites=0, favoriteMatched=0
  sync:    inProgress=true, syncedOnce=false,
           lastError="The resource could not be loaded because the App Transport Security policy requires the use of a secure connection."

GET /logs?tail=120
  [11:39:59] [auth] account active key=32637002… label=180****5606@189.cn new=true
  [11:39:59] [scan] start account=32637002…
  [11:41:26] [sync] start manual=false local fav=0 rem=0 lyr=0 off=0 del=0
  [11:41:27] [sync] fail: The resource could not be loaded because the App Transport Security policy requires the use of a secure connection.
  [11:41:48] [scan] done songs=1137 pages=2428 folders=1947 took=108.7s
  [12:09:30] [sync] fail: The resource could not be loaded because …
  [12:09:50] [debug] server failed: …Network.NWError错误-65569 - DefunctConnection
  [12:09:51] [debug] server ready http://192.168.8.121:8899 port=8899
```

同时确认在线调试在真机可用：`GET /status`、`/logs`、`/session`（15 个 Cookie 名称/域名/路径，无值）、`/songs?scope=all&limit=3`（返回真实歌曲 ID `325071285759398889` 等）、`/` 帮助、`/screenshot.png`（2,560,528 字节 PNG）全部从电脑成功访问。截图里显示「本地音乐 744」以及顶部「自动同步未生效：…App Transport Security…」Toast。

## 2. 根因

2.0.1 的 Info.plist ATS 字典是：

```json
{
  "NSAllowsArbitraryLoads": true,
  "NSAllowsArbitraryLoadsInWebContent": true
}
```

iOS 10+ 的规则：**只要同时出现 `NSAllowsArbitraryLoadsInWebContent`（或 `NSAllowsArbitraryLoadsForMedia` / `NSAllowsLocalNetworking`），`NSAllowsArbitraryLoads` 就会被忽略**（App Transport Security 文档）。于是：

- 登录页是 HTTPS，WKWebView 正常；所以能登录 / 扫描（扫描用的 API 是 HTTPS）。
- 同步要下载云盘根目录的 `云盘音乐收藏名单-*.json`，`resolveStreamURL` 拿到的下载地址是 **HTTP** 直链（或 https→http 重定向）；`URLSession` 请求被 ATS 拦截，报 `NSURLErrorAppTransportSecurityRequiresSecureConnection`（-1022）。
- 因此收藏一直同步不下来（`favorites=0 / favoriteMatched=0`），提示“自动同步未生效”；2.0.0 也有同样问题，只是当时没有真机同步到名单。
- 另外实测到：从后台回前台 / 切网络时 `NWListener` 偶尔进入 `.failed(DefunctConnection)`；旧代码只靠 `onAppBecameActive` 偶发重启（日志显示失败后约 0.2s 又 ready）。

## 3. 2.0.2 改了什么

- `project.yml`：**删除 `NSAllowsArbitraryLoadsInWebContent`，只保留 `NSAllowsArbitraryLoads: true`**。这样 `URLSession` 的 HTTP 直链请求恢复；WKWebView 登录页仍正常（HTTPS，全局允许也已覆盖）。
- `DebugServer.swift`：`NWListener` 进入 `.failed` 时，如果仍处于“应该运行”状态（`shouldRun`）且失败次数 ≤5，**1.2 秒后自动重建**；`.ready` 时清零重试计数；`stop()` 会取消自动重试。日志会写 `server retry N/5`。
- 版本 **2.0.2 (22)**（`project.yml`、`AppModel.appVersion/appBuild`、README/使用说明/验证记录同步）。

## 4. 云构建（GitHub Actions）

- 运行：**#50579441094** — https://github.com/favorite-s/cloudmusic-ios/actions/runs/50579441094
- 结果：**success**（2026-12-20 12:13 UTC 左右）；31 / 31 逻辑单测通过
- Artifact `CloudMusic-unsigned-ipa`（ID `17346987436`）：
  - `CloudMusic-2.0.2-unsigned.ipa`：**1,987,972 字节**
  - SHA-256：`43951e139868b68bd63210cbd99fefc40a1530cecd8d3d2e773702ea165fb481`
  - 原始 zip：`CloudMusic-2.0.2-ipa.zip`，1,978,003 字节，SHA-256 `39dae41bf1042df8d07a8d1ac61f9a59043656f0ec320a5d2207942badef6bbb`
- 新 IPA 的 Info.plist 已校验：
  - `CFBundleShortVersionString = 2.0.2`、`CFBundleVersion = 22`、`MinimumOSVersion = 16.0`
  - **`NSAppTransportSecurity = {"NSAllowsArbitraryLoads": true}`**（不再有 InWebContent）
  - `NSLocalNetworkUsageDescription` 存在；`NSBonjourServices = ['_cloudmusic._tcp']`；`UIBackgroundModes = [audio]`
  - 无 `_CodeSignature` / `embedded.mobileprovision`（未签名）
- 测试日志：`Executed 31 tests, with 0 failures` / `TEST SUCCEEDED`。

## 5. 真机复测（装 2.0.2 后）

> 写这份记录时 2.0.2 刚构建完，等装到真机后通过同一在线调试地址复测并补记结果。

计划验证：
1. 覆盖安装 2.0.2 → 打开 App → 设置 → 在线调试仍显示运行中（地址应还是 `http://192.168.8.121:8899`）；
2. 等 0.7s 防抖自动同步或 `POST /action/sync` → `GET /status` 应变为 `sync.syncedOnce=true`、`sync.lastError=""`、`favorites` 数量从云盘名单恢复；
3. `GET /logs` 应出现 `sync start` → `remote file=… fav=…` → 上传 / 完成，而不再有 ATS 报错；
4. 若上传阶段还有新错误（例如上传签章 / 删除旧名单），继续用 `/logs` 定位；
5. 验证扫描边扫边出：`POST /action/scan` 后轮询 `/status`，看 `scan.found` / `library.songs` / `/songs?scope=visible` 增长；必要时记录每 5 秒采样。

## 6. 验证边界

- 已实测（本版）：云构建 success；31/31 单测；新 IPA 的 ATS 字典为 `{"NSAllowsArbitraryLoads": true}`；真机 2.0.1 的在线调试全部 GET 接口可从电脑访问；真机复现 ATS 报错与 `DefunctConnection`；
- 待实测：2.0.2 安装后自动同步是否成功（下载远程名单 → 合并 → 上传）、真实边扫边出、真实播放 / 下载；2.0.2 没有重跑 21 屏 UI 截图（界面未改，截图沿用 2.0.1；`20-settings-debug` 上版本号仍显示 v2.0.1(21) 属预期）。
- 在线调试无鉴权、仅局域网、可在设置关闭；不暴露 Cookie 值。
