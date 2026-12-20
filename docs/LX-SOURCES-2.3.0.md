# iOS 2.3.0 · LX Music 自定义音源支持（实现 + 实测；仅测试分支，不发布）

> 状态：在测试分支 `lx-sources` 上实现并验证；**未 tag、未发布、未 push main、未改正式发布流程**（按 PC 会话要求）。
> 真机安装版 / 正式交付待用户验收后再走。

## 0. 背景与 iOS 现状

- 用户给了 19 个 **LX Music 自定义音源脚本（.js）** 链接，要求三端都支持、17 个可用源全部添加、不内置（作为用户自己的连接）、UI 只借功能不重排现有界面；PC 已完成并以 PC 为基准，Android 另行对齐。
- **iOS 2.2.4 源码里原本没有任何在线搜索 / 在线源模块**（没有 OnlineSource 模型、online-sources 存储、在线搜索 UI；只有歌词在线源）。所以 iOS 不是给现有“类型”加 LX 选项，而是补了**最小在线源 + 搜索 / 试听**链路。
- 用户/PC 确认的最小 UI 方案：不新增 tab、不重排首页 / 现有页面；设置新增「在线音乐源」卡片；管理 / 搜索用现有风格 sheet；首页 header 只加一个地球按钮作为在线搜索入口。**类型只做 LX**（LX 音源 .js）。
- 17 个可用源**只作一次性用户配置导入** `online-sources.json`（代码默认 `OnlineSourcesConfig.empty.sources == []`，绝不内置）；首次升级 / 新装时从资源种子写入用户配置，之后可编辑 / 启停 / 删除；删除后不会再次自动导入。**不含 ikun / 六音**（原始 + 加速均 404，未加入）。
- 本轮 **不包含上传云盘**（用户确认），iOS 只做 LX 源连接测试 + 搜索 + 试听；上传云盘仅 PC / Android 已有。
- 不改同步 schema / 既有同步口径（PC 为同步基准）。在线试听歌曲 id 以 `lx:` 开头，直链与播放头只在内存：不写云盘队列 / 曲库 / 本地音乐 / 最近播放 / 同步；歌词 / 偏移走设备层。

## 1. 实现摘要

### 1.1 用户配置 / 数据
- `OnlineSource { id, name, type:"lx", baseUrl, token:"", gdSource:"", enabled:true }`；`OnlineSourcesConfig { enabled, quality, sources:[] }`，文件 `Application Support/CloudMusic/online-sources.json`。
- 资源种子 `Sources/Resources/lx-sources-seed.json`：17 个 `lx-*`（长青、飞长道、鱼类、花、草、HelloWorld、欢音、Huibq、HYW、解放香、JuheApi、QDY、清凉、素音、星海、星澜、玉宁溪）。**仅首次导入用户配置**；`OnlineSourcesConfig.empty` 永远为空。
- 编辑 / 添加 / 删除 / 启停（设置卡片 + 管理 sheet）；类型显示 `LX 音源（.js）`；默认 `enabled=true`、`quality=0`（最高优先 flac24bit→…→128k，与 PC 同序）。

### 1.2 LX 脚本运行时（`Sources/OnlineLxRuntime.swift`）
- 系统 **JavaScriptCore**（`JSContext`）在独立串行队列执行脚本；注入 `globalThis.lx`：
  - `version='2.0.0'`、`env='desktop'`、`EVENT_NAMES`、`on/send/request`、`currentScriptInfo`（含 `rawScript`、解析的 name/description/version/author/homepage —— 花 / 草会读 rawScript）。
  - `utils.buffer.from/bufToString`（utf8/base64/hex/latin1）；`crypto.md5/randomBytes/aesEncrypt/rsaEncrypt`（CommonCrypto / CryptoKit / Security）；`zlib.inflate/deflate`（Compression，Promise）；`utils.request`。
  - 全局 `Buffer`、`btoa/atob`、`URL/URLSearchParams`、`setTimeout/setInterval/clear*`、`console`；`lx.request` 原生 URLSession 实现支持 `method/headers/timeout(ms)/form/body`、跟随重定向、JSON 自动解析、`{statusCode, headers, body, url}` 回调；`timeout` 0.5–25s 与 PC 一致。
  - 定时器原生 DispatchSourceTimer 桥；脚本异常 / Promise reject 带 message 回传（不把 JS 堆栈噪音塞 UI）。
- 加载：脚本 URLSession 下载（25s、≤4MB、UA）；**加载并发 ≤3**；初始化 25s 超时；搜索 28s、取链 22s 超时；初始化要求 `inited` 里的 `sources` 非空 + 存在 `request` handler。
- 脚本直连 raw 失败时 best-effort 尝试 `gh-proxy.com` / `ghfast.top` 加速镜像（不改用户配置；测试结果注明是否经过镜像）。当前 macOS runner 上 17 个全部 **raw 直连成功（via=raw）**。
- 测试源连接 = 下载脚本 + 初始化 + 校验 `sources`（不调用上游音乐接口），与 PC `testSource` 口径一致。

### 1.3 搜索（聚合 + 去重 + 部分失败）
- 用所有已启用 LX 源里声明 `actions` 含 `search` 的平台：实测 **飞长道 wy/kw/mg/qs、欢音 mg、素音 kw/mg**；其余源只 `musicUrl`。
- 无 search 源时提示“当前启用的 LX 音源都不支持搜索…请同时启用一个支持搜索的 LX 源（如飞长道）”。
- 容忍返回 数组 / `{list}` / `{data}` / `{songs}` / 单对象；按 `key = lx:<sourceId>:<platform>:<id>` 与 `platform|name|artist|album` 去重；每源≤24、总≤80。
- 单平台失败只进 `errors`（同平台有其它搜索成功不展示该平台失败）；其它平台结果保留；`loadErrors` 附带（脚本加载失败）。
- 结果行显示 歌名 / 歌手 / 来源脚本 / 平台 / 最高音质 / 时长；**「试听」**按钮。

### 1.4 试听（取链 + Range 探测 + AVPlayer）
- 顺序：**搜索来源优先**，其后按用户配置顺序回退所有支持该平台的已启用脚本；最多尝试 8 个支持 `musicUrl` 的脚本；每个脚本按 `normalizeQualityList(qualitys, quality).prefix(3)` 降级（默认 0：flac24bit→flac→hires→master→atmos→320k→128k…）。
- `musicUrl` 调用参数 `{ type: q, musicInfo: <搜索原始项 + name/singer/albumName/source/id> }`；结果容忍 URL 字符串 / `{url|musicUrl|playUrl|src|data}`；必须 http(s)。
- **Range `bytes=0-1023` 探测**：仅 **HTTP 200 / 206** 才交付；格式按响应 **content-type**（flac / mpeg→mp3 / mp4/m4a/aac→m4a / ogg / wav；无则 URL ext 再 quality 兜底）。
- 试听：AVPlayer 直接播放（`AVURLAsset` + UA/Referer HTTP 头）；临时 `lx:` 歌曲，`onlineStreamURLs` 内存直链；不写云盘队列 / 曲库 / 本地音乐 / 最近播放；不写 playback snapshot。播完 / 手动切回云盘歌照常。
- 失败时显示“所有 LX 音源取链失败：最近 3 条（源(音质)：原因）”；单平台搜索失败只“部分源失败”。
- 报告取链成功不含 Range 原始状态码（探测函数要求 200/206 才成功）；实测结果见 §2。

### 1.5 UI（只加最小入口，不改现有页面）
- 设置 →（同步卡片下）新增「在线音乐源」卡片：总开关（在线搜索与试听）、已启用 N/共 M 用户源、管理入口、在线搜索入口、说明。
- 首页 header：在排序 / 扫描旁新增一个地球按钮 → 在线搜索 sheet（不新增 tab / 不重排列表）。
- `OnlineSourcesView`：17 源列表（启停 Toggle / 测试连接 / 菜单 编辑·测试·删除）、测试全部（并发 ≤3）、连接测试汇总 N/N 通过、添加 LX 源。
- `OnlineSourceEditorView`：类型 `LX 音源（.js）`（本轮唯一类型）、名称、脚本地址、启用、测试连接（下载+初始化）、保存 / 取消。
- `OnlineSearchView`：搜索框 / 搜索；在线源摘要；空状态提示；错误卡（部分源失败）；结果列表 + 试听；管理音源入口；试听中 Progress；失败 Toast + 错误横幅；试听成功后关闭 sheet 并打开正在播放页。
- 现有 2.2.x 页面 / tab / 首页排序均未重排。

## 2. Actions 实测（LX 探针）

- 探针 job：**lx-probe**（`.github/workflows/build.yml` 中仅 `workflow_dispatch` 运行；macOS-15）。用同一份 `OnlineSources.swift` + `OnlineLxRuntime.swift` 编成命令行程序，真实网络（无系统代理）。
- 运行：`lx-probe` job 多次 success（报告由 `Tools/lx-probe/main.swift` 生成）：
  - 首轮：`docs/LX-PROBE-REPORT.json`（run #50606145206 / probe-9）：17/17 连接；kw 晴天 flac 573ms 成功；qs 320k m4a 3804ms 成功。
  - 修复 Range 探测实现后的复跑：`docs/LX-PROBE-REPORT-2.json`（run #50608009776 / probe-11）：17/17 连接；**kw 晴天这次上游回 410 死链**（kw-er.kuwo.cn ×3 音质都 410，回退欢音 / Huibq 也失败 → 归为部分源失败，其它结果保留）；**qs 320k m4a 仍稳定成功**（probe 206 audio/mp4，2520ms）。
  - 均为 17/17 连接测试通过（全 raw 直连，未用镜像）。
- 搜索「晴天」：**27 条**（与 PC 基准一致）：
  - 酷我音乐：晴天、晴天 (深情版)、晴天 (Live)（飞长道）
  - 汽水音乐：22 条（飞长道）
  - 素音：酷我 2 条
  - 部分源失败 4 条：飞长道·网易云音乐（响应解析失败）、飞长道·咪咕音乐（未找到相关歌曲）、欢音·咪咕音乐（没找到）、素音·咪咕音乐（未找到相关歌曲）——结果仍保留，符合 PC 基准“网易云/咪咕上游当前失败仅部分源失败”。
- 取链 / Range 探测 / 试听 URL：
  - 酷我 `晴天`（周杰伦）：首轮 **flac · 飞长道**，host `kw-er.kuwo.cn`，573ms 成功；复跑时上游回 **410**（死链；已拒绝，不当可播地址），按回退尝试了其它脚本 / 音质（欢音 320k、Huibq 320k/128k 等）仍失败，最终报“所有 LX 音源取链失败”，其它平台结果仍保留 → 符合“单个平台失败只是部分源失败”。
  - 汽水 `晴天（杰伦）`（哇欣）：**320k · HYW**，format **m4a**，host `sf6-cdn-tos.douyinstatic.com`，多次稳定成功（首轮 3804ms；复跑 2520ms；App 内 2169ms）；Range **206**、content-type **audio/mp4 → m4a**。
  - 其余平台（网易云 / 咪咕）搜索失败无结果；未取链。
- 连接测试各源耗时：长青 754ms、飞长道 86、鱼类 332、花 170、草 179、HelloWorld 17、欢音 132、Huibq 96、HYW 96、解放香 19、JuheApi 224、QDY 14、清凉 13、素音 82、星海 82、星澜 86、玉宁溪 145。
- 17 源声明：`飞长道` wy/kw/mg/qs 有 search；`欢音` mg；`素音` kw/mg；其余均为仅取链（与 PC 基准一致）。

## 3. 模拟器 UI / App 内用户配置验收（实测完成）

- 快照 run **#50606374931**（commit `988af79`，分支 `lx-sources`）：**success**，28 屏（原 25 + 3 新屏），烟测通过；断言 `version=2.3.0 build=45`。
- 快照 run **#50608015335**（commit `8924cdc`）：**success**，复测 28 屏 + LX 烟测；含 Range 探测 delegate 修复、在线试听失败不登出、`lx-playing` 等。
- 新截图：`25-settings-online.png`（设置→在线音乐源卡片，显示「已启用 17/17 个 LX 用户源·默认不内置」）、`26-online-sources.png`（在线音乐源管理 sheet：17 个源、启停、测试、菜单）、`27-online-search.png`（在线搜索 sheet，空状态 / 源摘要）。
- 原有 25 屏保留（版本 2.3.0）；App 内界面未重排；仅新增设置卡片 + 地球入口 + 两个 sheet。
- 烟测实测（`screenshots/debug/`）：
  - `GET /online/sources`：`count=17`, `enabledCount=17`, `defaultsAreEmpty=true`, `seedSourceCount=17`, `hasIkun=false`, `hasSixyin=false`；17 个 id：lx-changqing, lx-feichangdao, lx-fish, lx-flower, lx-grass, lx-helloworld, lx-huanyin, lx-huibq, lx-hyw, lx-jiexiang, lx-juhe, lx-qdy, lx-qingliang, lx-suyin, lx-xinghai, lx-xinglan, lx-yuningxi。
  - `POST /action/lx-test`：**17/17 通过**（2771ms）；各源 37–909ms。
  - `POST /action/lx-search?q=晴天`：**27 条**、9574ms；errors 4 条且是干净 message（飞长道·网易云：响应解析失败；飞长道·咪咕：未找到相关歌曲；欢音·咪咕：没找到；素音·咪咕：未找到相关歌曲）；前 6 条含酷我 3 + 汽水 3。
  - `POST /action/lx-play?index=3`（汽水「晴天（杰伦）」320k m4a）：**ok=true, 2169ms, format=m4a, host=sf6-cdn-tos.douyinstatic.com, quality="320k · HYW"`；随后 `/status`：`playback.current.id = lx:...qs:7711446756395255843`、`isPlaying=true`、`isPreparing=false`、`error=""` → App 内 AVPlayer 真正常试听（320K m4a）。
  - 注：该 debug 烟测前有既有 `/action/play?id=demo-01`（demo 模式云盘解析失败，会把 demo 会话置 loggedOut、截图 `lx-playing.png` 显示欢迎页）；LX 试听状态本身 `isPlaying=true`、current 为 lx 歌、无错误。真机登录态下不会出现 demo 会话失效。
  - `/status` 新增 `cloudFolderRefresh`（B 轻量刷新诊断）；另见 `docs/CLOUD-REFRESH-B-2.3.0.md`。
- 说明：`lx-playing.png` 里播放状态是 AVPlayer 真实起播；模拟器无声卡输出不影响 `isPlaying` 状态。

## 4. 验证边界 / 未做

- **不发布**：仅分支 `lx-sources` 的测试构建；未 tag / 未改 main / 未改正式交付目录 / 未改发布流程。正式版本待用户确认后再走。
- **iOS 上传云盘未做**（用户确认不作为本轮硬要求）；仅 PC / Android 已有。
- 真机 iPhone 网络：Actions runner 的 raw GitHub 全通；**真机是否能直连 raw 未知**——运行时已加 `gh-proxy.com` / `ghfast.top` best-effort 自动回退，但未在真机验证这两个镜像；若真机均不可达，可在“编辑 LX 音源”把脚本地址改为可访问的加速链接（用户自己的连接）。上游音乐 API 也可能在手机网络超时（单平台部分失败，其它保留）。
- AVPlayer 真实出声 / 锁屏控制 / 封面（试听会尝试加载搜索封面到内存）需真机确认；模拟器测试只验证 URL/API/播放状态。
- 连接测试 = 脚本下载 + 初始化；不代表上游音乐接口全部可用（实测 4 条部分失败）。
- 探针 / 快照为 macOS GitHub runner 网络；与国内真机网络可能不同。
- 搜索 / 试听在 `lx:` 设备层歌词（自动歌词）可能写设备层自动缓存；不写账号同步 / 云盘库 / 本地音乐 / 最近播放；`isDeviceOwnedSong` 已含 `lx:`。
- 本轮只支持 LX 类型；GD / flac 等其它在线源 iOS 仍没有（不在需求内）。

## 5. 关键文件

- `Sources/OnlineSources.swift`、`Sources/OnlineLxRuntime.swift`、`Sources/AppModel+Online.swift`、`Sources/UI/OnlineViews.swift`
- `Sources/Resources/lx-sources-seed.json`（17 用户配置种子，仅首次导入）
- `Tools/lx-probe/main.swift`（macOS 命令行实测探针）、`docs/LX-PROBE-REPORT.json`（探针报告）
- `.github/workflows/build.yml`（仅 workflow_dispatch 增加 lx-probe job）、`.github/workflows/ui-snapshots.yml`（新增 LX 烟测与 3 屏）
- `Sources/AppModel.swift` / `+Player` / `+Local` / `UI/SettingsView.swift` / `UI/MainScreen.swift` / `UI/DemoSupport.swift` / `DebugServer.swift`（最小接入）

## 6. 回执

- 17 源加入用户配置：**是** — 17 个 `lx-*`（全部 enabled）一次性导入用户配置 `online-sources.json`；代码默认 `sources=[]`；不含 ikun / 六音（404）；可编辑 / 启停 / 删除；用户删空后不会再次自动导入。
- 连接测试：**17/17 通过**（命令行探针 run #50608009776；App 内 `/action/lx-test` **17/17**、2771ms，run #50606374931）。
- 搜索「晴天」：**27 条**（酷我 3 + 汽水 22 + 素音酷我 2；4 条部分源失败提示；与 PC 基准一致；App 内 9574ms）。
- 试听：App 内已实测 **汽水「晴天（杰伦）」320k m4a（HYW）**：2169ms，`isPlaying=true`、`isPreparing=false`、`error=""`；命令行探针 Range 探测 206 audio/mp4 通过（2520ms）。酷我「晴天」首轮 flac 573ms 成功；复跑时上游 410 死链，回退其它脚本失败，归为部分源失败（不交付 410）。
- 上传云盘：**本轮 iOS 未含**（如实注明；仅 PC / Android 已有）。
- 构建 / 单测 / 截图：见 §1、§3 与 `docs/CLOUD-REFRESH-B-2.3.0.md`（B 后 38 单测）；**未 tag、未 push main、未发布、未改正式交付**。
- 最终测试构建（含 B）：**#50609588369**（commit `90b792f`，分支 `lx-sources`）**success**，**38/38 单测通过**；IPA 2,466,071 字节 SHA-256 `4651bd423aff5179b624b0a3256cfb1659326dca1049823254323bb53b72dc22`（测试包，不发布）。B 的 2 条合并单测见 `docs/CLOUD-REFRESH-B-2.3.0.md`；B 无 UI 改动，28 屏沿用 #50608015335。
- 已知差异：iOS 搜索目前顺序聚合（PC 正在做并行 / 大小显示 / normalized name+size 去重 / 无损优先 / 保留搜索状态 —— 本轮仅 PC，iOS 后续按最终口径跟进）；iOS 试听是临时直链 AVPlayer，不写云盘队列 / 曲库 / 本地音乐 / 最近播放 / 同步；iOS 无上传；iOS 无在线 GD/flac 源（只 LX）。
