# 在线调试 · 局域网 HTTP（iOS 2.0.1）

设置 → **在线调试**（在「诊断与日志」下面）。

- 默认开启，监听 `0.0.0.0:8899`；卡片上会显示手机当前地址，例如 `http://192.168.1.23:8899`，可一键复制。
- 手机和电脑连**同一个 Wi-Fi**，在电脑浏览器 / curl 访问该地址即可。
- 首次开启会弹 iOS「本地网络」权限，请点**允许**；如果误点拒绝：系统设置 → 隐私与安全性 → 本地网络 → 云盘音乐 → 打开（或先关再开 App 内的在线调试开关）。
- 不需要调试时请在 App 里关闭该开关（端口立即停止监听）。**不要在公共 Wi-Fi 下开启**。
- 只监听局域网；不返回 Cookie 值、密码、完整下载地址；不提供删除/修改账号等操作。
- 真机同时通过 Bonjour 广告 `_cloudmusic._tcp`（`NSBonjourServices`），便于发现；端口固定 `8899`。
- App 被系统切到后台后服务会被挂起，回来前台自动恢复；连接不上时确认 App 在前台。

## 快速开始

```bash
# 把 IP 换成 App 设置里显示的地址
BASE=http://192.168.1.23:8899

curl "$BASE/"                       # 帮助 + 全部接口
curl "$BASE/status?pretty=1"        # 总状态
curl "$BASE/songs?scope=all&limit=100"
curl "$BASE/logs?tail=200"
curl -o screenshot.png "$BASE/screenshot.png"

curl -X POST "$BASE/action/scan"    # 开始扫描（列表边扫边出）
curl -X POST "$BASE/action/sync"    # 手动云同步
curl -X POST "$BASE/action/play?id=<songId>"
curl -X POST "$BASE/action/pause"
curl -X POST "$BASE/action/resume"
curl -X POST "$BASE/action/seek?seconds=30"
```

`/action/*` 只负责“接受动作”并立即返回，结果请随后轮询 `/status`（或看 `/logs`）。动作会写进诊断日志（`[debug]`）。

## GET 接口

| 路径 | 说明 |
|---|---|
| `/` `/help` `/api` | 帮助 JSON：全部接口、示例、字段说明 |
| `/status` | 总状态：版本 / 登录状态（账号打码）/ 当前页 / 扫描进度 / 曲库数 / 播放 / 同步 / 缓存统计 / 设置摘要 / 调试服务状态。`?pretty=1` 美化 |
| `/songs` | 歌曲列表。`scope=visible`（默认，当前显示列表）、`scope=all`（全部原始曲库，含已删除）、`scope=favorites`（当前合并后的喜欢列表）；`limit` 默认 200 / 最大 1000、`offset`、`q` 关键词。返回 `total/count/songs[]`，每首含 `id/title/artist/rawName/size/sizeText/favorite/downloaded/current` 与 `scan` 进度 |
| `/logs` | 诊断日志尾部纯文本。`tail` 默认 200、最大 2000 行（合并 2MB 滚动日志 + 当前日志） |
| `/session` | 登录会话概况：auth 状态、账号打码、Cookie 数量、是否有 `COOKIE_LOGIN_USER`、Cookie 的 `name/domain/path`（**不含值**）、WKWebView 是否也有登录 Cookie |
| `/screenshot.png` | 当前 App 屏幕截图（PNG，含当前页面 / 弹层 / 正在播放页） |

### `/status` 常用字段

```json
{
  "app": "云盘音乐", "version": "2.0.1", "build": "21", "time": "...", "demo": false,
  "auth": { "state": "loggedIn", "account": "180****5606@189.cn", "loginSheetOpen": false },
  "page": "library", "libraryTab": "local", "search": "",
  "scan": { "isScanning": true, "failed": false, "found": 218, "folders": 245, "pages": 12,
            "message": "正在扫描… 已发现 218 首", "liveListCount": 218, "visible": 218 },
  "library": { "songs": 218, "planLocal": 218, "favorites": 5, "planFavorites": 5,
               "visible": 218, "deleted": 1, "recent": 8, "downloadsDone": 2, "downloadsActive": 0 },
  "playback": { "current": null, "isPlaying": false, "progress": 0, "duration": 0,
                "mode": "顺序播放", "queueCount": 0, "queueIndex": 0, "error": "" },
  "sync": { "inProgress": false, "dirty": false, "syncedOnce": true, "lastFile": "云盘音乐收藏名单-....json",
            "lastSyncAt": 1766..., "lastError": "", "status": "自动同步" },
  "cache": { "lyricFiles": 0, "coverFiles": 5, "...": 0, "totalBytes": 0 },
  "settings": { "debugServerEnabled": true, "mergeSameName": false, "cacheLimitMB": 150, "...": "..." },
  "debugServer": { "address": "http://192.168.1.23:8899", "port": 8899, "isRunning": true,
                   "isStarting": false, "lastError": "" }
}
```

> **扫描边扫边出**：扫描期间可反复拉 `/status` 或 `/songs?scope=visible`。`scan.found` / `library.songs` / `songs[].count` 会随着每读完一个文件夹逐步增加，`scan.isScanning` 最终变 `false`。若失败：`scan.failed=true`、`library.songs` 恢复为扫描前的旧曲库数量，`scan.message` 给出原因。

## POST 动作

| 路径 | 说明 |
|---|---|
| `/action/scan` | 开始扫描（已登录且当前没在扫描）。立即返回 202 含义的 `accepted:true`；用 `/status` 看进度。扫描中列表实时刷新 |
| `/action/sync` | 手动云同步（与设置里的「立即同步」相同；合并优先，v2） |
| `/action/play?id=<songId>` | 播放指定歌曲并打开正在播放页。`id` 可从 `/songs` 取（例如 `demo-01` 只在 `-uiDemo` 演示模式里有） |
| `/action/pause` / `/action/resume` / `/action/toggle` | 暂停 / 继续 / 播放暂停切换 |
| `/action/next` / `/action/prev` | 下一首 / 上一首（暂停时为自动播放语义，同 App 内按钮） |
| `/action/seek?seconds=30` | 跳转进度（暂停时会自动播放） |

返回示例：

```json
{ "ok": true, "action": "scan", "accepted": true, "message": "已开始扫描；…" }
```

错误（`ok:false`）会带 `status`、`error`、可能还有 `hint`：`400` 参数缺失、`404` 未找到、`405` 方法不对、`409` 未登录 / 扫描进行中。

## 样例：远程看扫描是否“边扫边出”

```bash
# 1) 触发扫描
curl -s -X POST "$BASE/action/scan"
# 2) 每隔 1 秒看进度（直到 isScanning=false）
while true; do
  curl -s "$BASE/status" | python3 -c 'import json,sys; s=json.load(sys.stdin)["scan"]; print(s["isScanning"], s["found"], s["folders"], s["message"])'
  sleep 1
done
# 3) 也可以看当前实时列表
curl -s "$BASE/songs?scope=visible&limit=5" | python3 -m json.tool | head -40
```

## 排查

| 现象 | 处理 |
|---|---|
| 设置里没有地址 / 显示未连接 Wi-Fi | 手机连 Wi-Fi；点卡片「刷新地址」。用蜂窝网络时没有局域网地址 |
| 卡片显示「未启动」+ 错误 | 看错误文案；关闭再打开开关重试；确认 8899 未被占用 |
| 电脑打不开 | 确认同一 Wi-Fi、App 在前台、卡片显示「运行中」；先 `curl -v http://手机IP:8899/status`；部分路由器/公共 Wi-Fi 开了 AP 隔离，需换网络或手机热点 |
| 能看到地址但连接超时 | iOS 本地网络权限未允许：系统设置 → 隐私与安全性 → 本地网络 → 云盘音乐；或换手机热点试 |
| 想抓请求日志 | `curl "$BASE/logs?tail=200"`；更详细扫描日志请先在 App 设置打开「详细日志」 |
| 上传 / 同步出问题 | 先 `/action/sync`，再看 `/status` 的 `sync.lastError` 与 `/logs`；设置 → 诊断与日志 可导出完整日志 |
| 担心隐私 | 关闭开关，端口立即停止；不要在不信任的 Wi-Fi 或公共网络下开启。接口不返回 Cookie 值 / 密码 / 完整直链 |

> 注：`/action/play` 等播放动作在真实设备上能否出声最终取决于云盘直链与 AVPlayer；`/status` 的 `playback.error` 会记录失败原因。演示模式（`-uiDemo`）下没有真实云盘账号，播放会失败，仅用于界面 / 接口烟测。
