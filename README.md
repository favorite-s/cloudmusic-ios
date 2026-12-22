# 云盘音乐 · iOS 2.3.10

天翼云盘私人音乐播放器（iPhone / iOS 16+）。以 **手机版 9.17.0** 和 **电脑版 1.0.0** 的界面、功能、设置与同步标准为参考，重新写的原生 SwiftUI 版本；在 Windows 上通过 GitHub Actions 的 macOS 构建机产出**未签名 IPA**，用你自己的证书签名安装即可。

> 不收费、无广告、无会员功能。音乐文件来自你自己的天翼云盘账号。

## 交付物 / 出包位置

| 文件 | 说明 |
|---|---|
| `dist/CloudMusic-2.2.4-unsigned.ipa` | **未签名 IPA**（签名用） |
| `dist/CloudMusic-2.2.4-ipa.zip` | 同上（GitHub Actions Artifact 原包） |
| `README.md` | 本说明 |
| `使用说明.md` | 面向使用的简短步骤（安装、登录、同步、设置） |
| `docs/ONLINE-DEBUG.md` | **在线调试**：局域网 HTTP 接口、curl 示例、安全与排查 |
| `docs/VERIFICATION-2.2.4.md` | **当前版验证**：上传前重读最新再合并、远端较新歌词 / 偏移即时刷新当前播放；PC 同步基准定稿 |
| `docs/VERIFICATION-2.2.3.md` | 2.2.3 验证：左右滑切歌单 / 左缘右滑返回 / 设置与滚动卡顿日志审计 + 性能修复 |
| `docs/VERIFICATION-2.2.2.md` | 2.2.2 验证：歌词 / 偏移 per-song 三端口径、同步提示弹窗开关、锁屏歌词 |
| `docs/VERIFICATION-2.2.1.md` | 2.2.1 验证：手势按钮移除 / 碟片去卡顿 / 歌词滚动与点空白 / 底栏封面 / Android 式歌词搜索 / 自动同步取消修复 |
| `docs/VERIFICATION-2.2.0.md` | 2.2.0 验证：本地音乐（下载 + 导入）/ 已下载 / 设备歌词 / 云盘库按账号 / 退出后本地入口 |
| `docs/VERIFICATION-2.1.0.md` | 2.1.0 验证：操作手势 / 扫光 / 底栏 / 我喜欢的排序 + 构建与单测、对拍（已并入 2.2.0） |
| `docs/VERIFICATION-2.0.2.md` | 上一版：真机在线调试发现 ATS 问题并修复的记录 |
| `docs/` | 同步协议、功能对照、[2.0.1 验证记录](docs/VERIFICATION.md)、25 张界面截图 |
| `Sources/` | Swift 源码（SwiftUI + AVFoundation） |
| `Tests/LogicTests.swift` | 命名整理 / LRC / 同步合并的纯逻辑单测 |
| `.github/workflows/build.yml` | 云构建 + 单测 + 打包 IPA |

历史提交：`v1.2` 是更早的云盘原型（只有扫描/播放/歌词雏形）；`v2.0.0` 为重写版；`v2.0.1` 增加「扫描边扫边出」与「局域网在线调试」；`v2.0.2` 修复 iOS ATS 配置导致的云同步 ATS 报错；`v2.1.0`（未单独发布，改动并入 2.2.0）对齐 Android 播放页手势 / 平滑扫光 / 底部播放条 / 「我喜欢的」按收藏时间排序（与 Android、PC 三方统一 id-first tie-break）；`v2.2.0` 新增本地音乐（下载 + 导入 + 歌词）、已下载管理页、设备级歌词层、云盘库按账号、退出/换号后的本地入口；`v2.2.1` 修掉播放页/歌词页卡顿、歌词空白点回封面、歌词搜索改 Android 式大卡片实时高亮、自动同步「已取消」误报，底栏封面更大进度环更细；`v2.2.2` 明确歌词修改 / 偏移一律按歌（song id）存储与同步、三端统一口径；设备层镜像仅当当前云盘库含该 id；设置→云同步增「同步提示弹窗」总开关；`v2.2.3` 首页左右滑切「云盘音乐 / 我喜欢的」、正在播放左缘右滑返回；按真机日志 + 全代码审查修点设置 / 上下滑卡顿；**`v2.2.4` 上传前重读云盘最新名单并按 id 再合并（≤3 轮，latest 稳定才上传）、远端较新歌词 / 偏移合并后当前播放立即刷新；PC 为同步基准、三端同步口径定稿**。

> **2.0.2 修复重点**：iOS 10+ 的 ATS 规则里，只要 `NSAllowsArbitraryLoadsInWebContent` 等细分键存在，`NSAllowsArbitraryLoads` 就会被忽略 → `URLSession` 下载云盘同步名单里的 `http://` 直链时报 `The resource could not be loaded because the App Transport Security policy requires the use of a secure connection.`。2.0.2 去掉 `NSAllowsArbitraryLoadsInWebContent`，只保留 `NSAllowsArbitraryLoads: true`（登录页是 HTTPS，WKWebView 仍正常）。

> **2.3.10 更新重点（搜索编辑可退出 + 启动 rebuild 1.3s×3 修复）**：
> - 2.3.9 真机出现“系统收起键盘但搜索框仍聚焦” → `searchEditing` 卡在提示页，无按钮/左缘手势可退出。2.3.10：提示页顶部加**「收起键盘」胶囊按钮**；**点提示空白处**；**屏幕左缘右滑**；`dismissSignal` 强制失焦并应用草稿；监听 `UIResponder.keyboardWillHideNotification`（系统收键盘但焦点残留时自动退出、显示已应用结果）。四种方式都回列表（有草稿按草稿过滤）。
> - 2.3.9 启动日志 `[perf] rebuildDisplay ... 1156首 took=1307ms` ×3：`SongName.versionBase` 每首每轮重新编译 `NSRegularExpression`。**NameLogic 静态正则缓存**；去掉 `restorePlaybackIfNeeded` 与 `activateAccount` 的两次多余 rebuild。预计启动少 3s+。
> - 2.3.9 实测：自动无变化 sync **135ms**（只 1 页 list=126ms）；启动 sync 1.777s（list=258ms + download=1509ms）；2.3.5 对应 1.05s / 6.94s / 22.4s / 98.4s 超时。
> - **2.3.10 追加：聚合在线搜索提速 + 大小 MB**：17 个已启用 LX 源脚本加载改为**一次并行**；raw/gh-proxy/ghfast **同时竞速**（6s 超时）；**脚本磁盘缓存 3 天**；打开搜索页即预加载。搜索改为**增量显示**（每完成一个平台立刻合并进列表，顶部显示「还在聚合 x/y」），provider 超时 28→**9s**，同查询缓存 90→**300s**；日志 `[online] preload/search start/progress/done took`。在线结果行新增**大小 MB**：原始项有 size 用真实值；多数 LX 搜索结果无字节数 → 按 时长×最高音质 估算并标「约 X MB」。
> - 构建 #51042526203；快照 #51042536625；详见 `docs/VERIFICATION-2.3.10.md`。

> **2.3.9 更新重点（搜索键盘打字卡死修复：提交式搜索 + 编辑中卸载重列表 + 索引）**：
> - 2.3.6 的 160ms 防抖在中文输入法/慢速按键下仍会逐键触发 `model.searchText → applySearchFilter → 整页/双页 TabView 重算`（拼音组合与候选停顿常 >160ms）→ “打不了”。2.3.9 改为**提交式**：打字/拼音组合/候选/退格（非空）只改 42pt 输入框局部 `draft`，**完全不碰 model/列表/progress**；仅在键盘“搜索”、新增“搜索”胶囊（draft≠已应用）、清空 X、失焦、删到空时应用。
> - 聚焦编辑时 `searchEditing=true`：**卸载 libraryPager(TabView 双页)/statusRow/songList**，只显示轻量提示（输入后点搜索）；提交/失焦/清空后恢复并显示过滤结果。`isSearchEditing` 期间 `handleTick` 跳过 progress（退后台/播放页照常）；页面切换/消失重置。
> - 预计算搜索索引（小写 title+artist+rawName，首次非空搜索懒建，rebuild 失效）；`applySearchFilter` 只 `contains`；deleted 仍仅 rawName。日志 `[search] edit begin/end`、`apply q=... results=... took=..ms`。
> - 构建 #50791761264；快照 #50791771449；详见 `docs/VERIFICATION-2.3.9.md`。

> **2.3.8 更新重点（同步慢优化 / 等待可见）**：
> - 同步不再每次全量：远端名单（lastFile）没变且本地不 dirty → **只 1 页根目录 list 就结束**（不下载/不解析/不合并/不写盘）；本地改动而远端没变 → 跳过 download 直接 pre-upload re-read → 上传。上传 pre-upload 重读与 after-list 校验保留。
> - `listRootFilesAll` pageSize 60→**100**（根目录约 72 项 1 页）；上传 `getBriefInfo`+`getRsaKey` 并发；after-list 与删旧名单并发；下载 timeout 25→15s。
> - 触发合并：sync 期间只有本地 changedAt 真的前进才排下一轮；新鲜度触发不连续排两轮；启动 <30s 且不 dirty 跳过；关播放页不再触发；本地改动 debounce 0.7→0.4s；B `/云盘音乐` 刷新在同步/脏数据/即将同步时让路，sync 后不立刻 B。
> - `applyMergedSyncResult` 仅变化项写盘/reload；`rebuildDisplay` 仅收藏/删除真变化才跑；耗时日志 `[sync] ... list/download/merge/apply/upload/afterDelete/took`、`[perf] rebuildDisplay`；`/status.sync.lastTookMs/lastTrigger`。
> - UI：云盘音乐页状态行新增同步胶囊 **同步中… / 已同步 HH:mm / 同步失败 / 同步**（可点=手动同步）；收藏页副标题显示同步中/上次成功时间，原「同步」按钮保留。
> - 构建 #50634049965（45/45）；快照 #50634056151；详见 `docs/VERIFICATION-2.3.8.md`。

> **2.3.7 更新重点（账号同步排除设备歌曲 / mergeSameName 默认 true；含 2.3.6 搜索输入与整理）**：
> - **账号同步跟账号走，本地下载的除外**（PC 主持用户新口径）：已下载云盘歌 / 本机导入 / 在线试听的歌词、偏移、chosen **只走 deviceLyrics 设备层**；`shouldMirrorDeviceLyric` 恒 false；同步 local state 3 处用 `accountSyncLyrics/Offsets` 过滤设备 id；`applyMergedSyncResult` 过滤远端结果中的设备 id；`offset(for:)` 设备只读设备层；同步前 `migrateAllDownloadedLyricsToDeviceIfNeeded` 只补空迁移；收藏/删除仍属账号同步。
> - **默认 `mergeSameName=true`**（三端统一；已有显式 false 保留，缺省字段 decode 也 true）。
> - 含 2.3.6：`LibrarySearchBar` 局部 draft/focus + 160ms 防抖 + 搜索只过滤预建 base；`_YYYYMMDD[_HHMMSS]` 与纯数字 `_N` 后缀归自动整理（9277 不特判、不误杀；Android 9.19.11 / PC 已同口径）。
> - 构建 #50626050789（45/45）；快照 #50626056928（27 屏）；详见 `docs/VERIFICATION-2.3.7.md`。

> **2.3.6 更新重点（搜索输入不卡 / 上传时间戳与纯数字 _N 后缀整理）**：
> - **搜索输入**：`LibrarySearchBar` 独立子视图（局部 draft + 局部 FocusState）；敲字/唤出键盘只重算 42pt 输入框，不重算 LibraryPage/双页 TabView；160ms 防抖；清空/回车即时；`searchText.didSet` 只过滤预建 base（不再 buildPlan/收藏匹配/整理）；外部清空同步。
> - **合并整理**：`SongName` 新增 `stripUploadTimestamp`（末尾 `_YYYYMMDD[_HHMMSS]`，前缀 `_`/空白 + 合法日期）与 `stripNumericIdSuffix`（`^\d+_\d{1,3}$`，如 230435527_2→230435527）；接入 versionBase/of/displayTitle，归「自动整理曲库」；不改 raw 文件名/id。9277 不作特判，原 clean/同名合并照旧；新规则只匹配带后缀的纯数字基名，不误杀 9277 / 9277☆…_3 / Track_2。
> - 真机 1141 raw / 670 行：3 组上传时间戳（盗将行/某某/你是年少的欢喜）应合并（预计 670→664）；dd 的 9 首显示去掉 `_2`；Android 9.19.10 现状也未处理，已把同一口径与 9277 澄清发给 Android 同步。
> - 构建 #50624589802（44/44）+ 补 9277 澄清测试 build #50624906563；快照 #50624595640；详见 `docs/VERIFICATION-2.3.6.md`。

> **2.3.5 更新重点（歌词搜索 / 自动匹配 / 扫光对齐 Android）**：
> - **歌词综合打分**（`LyricMatchLogic`）：歌名 0.42 + 歌手 0.22 + 版本 0.12 + 真实时长 0.24；Live/伴奏/DJ/女声/翻唱等版本词、错歌手、时长差都降权；同一份词去重保留最高分。手动「换歌词」与自动匹配共用。
> - **四个来源都取真实时长**（网易 ms / QQ s / 酷狗 ms / LRCLIB s）；每个来源内候选歌词并发抓；同 query 3 分钟缓存；卡片显示「时长」，排序说明改综合排序。
> - **自动匹配**：先歌手+歌名；总分弱/歌手或歌名不吻合时，再并发补「仅歌名 / 去 Live 等版本词 / 基础歌名」并重排；**旧 auto 缓存后台重排**（先显示旧词，成功后无缝替换；手动 chosen 永不覆盖；失败 10 分钟退避）；日志带 score。
> - **扫光对齐 Android**：AVPlayer 观察器 0.25→**0.06s**（对齐 Android 60ms 歌词循环；progress 仍播放页 0.25s / 列表 1.0s 节流，仅换行当拍强制重锚）；**底栏歌词每帧自己求当前行+扫光**（不再等 1.0s 换行）；**最后一句固定 4 秒扫完**（旧版用整首歌时长，尾奏长时偏慢）。
> - 构建 #50621490928（43/43 单测）；快照 #50621496135（27 屏）；歌词探针 #50621935580；详见 `docs/VERIFICATION-2.3.5.md`。

> **2.3.4 更新重点（页面切换过渡 / 滑动时暂缓 progress / 播放图标居中）**：
> - **页面切换 UI 过渡**：云盘音乐 ↔ 设置 / 最近播放 / 本地音乐 / 已下载 / 已删除 增加 0.24s 轻滑淡入（opacity + 18pt offset，前进从右进 / 返回从左进；`AppPage` 用 `.id(page)` 触发）；只动 transform+opacity，不参与布局、不 rebuild/不 buildPlan；从抽屉切页时抽屉 0.18s 滑出 + 页面过渡并行。
> - **滑动更顺**：`libraryPager` 被动 `DragGesture`（不改 @State、不接管分页）在左右翻页 / 列表滚动时暂缓 progress 发布（松手 0.65s 后恢复；播放页/设置页逻辑不变）→ 不再有 1s 整页重算撞进原生分页动画。
> - **图标居中**：删除底栏与播放页 `play.fill` 的 Android 式手动右移（1.5pt / 2.5pt）；SF Symbols 已光学对齐，暂停态 play 三角此前实测偏右 ~2.15pt，现 ZStack 居中。审计其它按钮图标（prev/next、模式、红心、header、设置）均固定 frame/ZStack 居中，无需改。
> - 构建 #50618010337（38/38）；快照 #50618015442（27 屏）；详见 `docs/VERIFICATION-2.3.4.md`。

> **2.3.3 更新重点（设置返回 / 设置滚动 / 主页再提速）**：
> - **设置返回不卡**：从设置返回云盘音乐时不再无条件 `rebuildDisplay()`（1141 首 plan + 收藏匹配 + 双页过滤 + TabView 重建）；用 `displayDirtyWhileSettings`：设置页没改显示相关数据 → 直接复用进设置前的 plan / 双页缓存（只换 visible 引用 + 定位）；改了排序/合并/收藏/删除/搜索词才重建。搜索框清空在设置页不触发 rebuild（手动 dirty）。
> - **设置滚动不掉帧**：`page == .settings && appIsActive` 时**完全不发布 progress**（设置页不挂 PlayerBar；之前 1Hz 每秒整页重算）；设置页锁屏/退后台 `appIsActive=false` 恢复 0.25s 发布（锁屏歌词照常）；离开设置自动恢复。
> - **主页再顺**：列表 progress 发布 0.75→**1.0s**；`SmoothKaraokeText` 外推 0.85→**1.15s** 保持底栏扫光连续；播放页仍 0.25s；保留 2.3.2 预建双页 + 原生 TabView(.page)。
> - 构建 #50615779835（38/38）；快照 #50615784805（27 屏）；详见 `docs/VERIFICATION-2.3.3.md`。

> **2.3.2 更新重点（对齐 Android ViewPager2 / 设置打开流畅 / 最终免费声明）**：
> - **主页分页**：`云盘音乐 / 我喜欢的` 改为预建双页 + 原生 `TabView(.page)` 跟手滑动（不重建、不 buildPlan、无滑完 spring 大列表动画）；`setLibraryTab` 只换 visible 引用；搜索/收藏/删除/定位/播放队列按本页列表；不再自定义横向 DragGesture（与 Android ViewPager2 + offscreenPageLimit 1 同思路）。
> - **打开设置**：去掉全局 drawer 隐式动画（抽屉点设置即关即切）；设置页不挂 PlayerBar（无 60fps 扫光/碟片）；进度发布列表 0.75s、设置 1.0s、播放页 0.25s；保留后台缓存统计 / LazyVStack / B 后台轻量刷新。
> - **最终免费声明**：「免费工具 · 无广告 / 无会员 · 不接受商业合作」；App 源码与 2.3.2 IPA 全包扫描旧词 0 命中。
> - 2.3.0 LX 源 + B、2.3.1 的防误触/设置右滑/搜索并行/去提示词/撤旧入口全部保留；测试构建 #50613165600（38/38）；快照 #50613170724（27 屏）。详见 `docs/VERIFICATION-2.3.2.md`。

> **2.3.1 更新重点（测试分支 `lx-sources`，未发布；PC 为同步基准）**：
> - **2.3.0 新增**：LX Music 自定义音源（17 个 `lx-*` 一次性导入用户配置，默认不内置；设置「在线音乐源」卡片 + 在线搜索/试听 sheet；17/17 连接、搜索「晴天」27 条、320k m4a 试听）；B 轻量刷新 `/云盘音乐`（按 fileId 合并，只增改不删，新增>0 提示）；上传云盘 / A 整理文件夹 iOS 未做。
> - **2.3.1 修复**：主页左右滑不再误触播放（TapGesture + 横向滑动屏蔽窗口）；设置及最近播放/本地/已下载/已删除左缘右滑返回；B 轻量刷新移后台（nonisolated URLSession + 解码）、缓存 folderId、仅首页且 10s 节流；列表 progress 发布 0.5→0.75s；LX 搜索 provider 并行（App 内 9.6s→2.2s）+ 90s 缓存 + 保留上次结果；搜索页去掉大段提示词（只搜索框 / 聚合结果）；**撤掉旧支持入口与二维码**（删旧弹窗/二维码/设置与抽屉入口；关于改「免费工具 · 无广告 / 无会员 · 不接受商业合作」）。
> - 测试构建 #50611196418（38/38 单测）；快照 #50611201822（27 屏）。详见 `docs/VERIFICATION-2.3.1.md`。

> **2.2.4 更新重点（同步对拍收尾，以 PC 为同步基准）**：
> - **上传前重新读最新**：首轮 merge 后若需要上传，先重新列云盘 + 下载最新名单，与当前本机（含期间新改动）再按 id 合并；latest 的 id/name 变了就继续合并（最多 3 轮），稳定后才上传；重读后不需要上传则走 no-upload；期间本机改动会继续 dirty / 排下一轮；旧名单删除用最后一次 fresh 列表。日志有 `pre-upload re-read …`。避免第一天读到的旧 extras 覆盖其它设备在同步期间的新改动。
> - **远端较新歌词 / 偏移 → 当前播放立即刷新**：`applyMergedSyncResult` 在 `lyricsChanged || offsetsChanged` 时立刻 `reloadCurrentLyricsFromStore()`；重写后的 reload 即使只有 offset 变化也 `updateCurrentLine(force:true)` → 当前句 / 底栏 / 播放页 / `lyricOffsetMs` / 锁屏第二行当场更新，不用切歌；设备歌曲只读设备层（账号远端不覆盖设备层）。
> - **同步口径定稿（未改 schema）**：PC 121 单测 + 22 项 A/B 探针（tie=local、无 chosen 墓碑、仅当前云盘库镜像、±30000、pos+offset、归零 0 记录、local: 不写共享）；iOS 36/36 单测；Android 待最终回执。**PC 会话为同步基准**。
> - App 内 UI 与 2.2.3 相同（无界面改动）；本轮只改同步状态机 + 当前歌词重载 + 版本号。

> **2.2.3 更新重点（手势 + 流畅度）**：
> - **首页左右滑**：在「云盘音乐」左滑 →「我喜欢的」；在「我喜欢的」右滑 →「云盘音乐」；横向主导（>64pt 且 >1.5×纵向）才切换，上下滚动列表不受影响；切 tab 有 Haptic + spring 胶囊动画。
> - **左缘右滑返回**（对齐系统返回手势）：正在播放（封面页 / 歌词页）从屏幕左缘 36pt 内右滑 → 歌词页回封面页、封面页回首页；上滑进歌词 / 点空白回封面 / 顶部下滑 / 点句 / 歌词纵向滚动都不受影响；左上向下箭头仍在。
> - **点设置 / 上下滑卡顿（真机日志 + 全代码审查）**：
>   - 根因：`progress` 每 0.1s 发布（单一 EnvironmentObject）→ 671 行列表 + 整页设置 10Hz 重算；点设置时 `rebuildDisplay` 白算 671 首 plan + `SettingsView.onAppear` 主线程同步扫上千缓存文件；缓存完成 / 每 2 分钟自动同步 `no upload needed` 也无条件 `rebuildDisplay`；设置页 8 张卡片一次性 `VStack` 全建。
>   - 修复：tick 0.1→**0.25s**；`progress` 发布按页降频（**播放页 0.25s / 列表 0.5s / 设置 0.75s**；扫光仍由 TimelineView 外推≤0.85s）；落盘 4 tick≈1s、暂停前抓精确 currentTime；`page == .settings` 时 `rebuildDisplay` 直接 return；`refreshCacheStats` 改后台枚举（Task.detached utility + 取消 + 回主线程）；SettingsView 改 `LazyVStack`；同步仅显示相关变化（收藏 / 墓碑 / 删除）才 `rebuildDisplay`，仅歌词 / 偏移只重读当前歌词，无变化不重建。
> - 2.2.2 的 per-song 歌词 / 偏移与三端统一、同步提示弹窗开关、锁屏当前歌词、media type；2.2.1 的手势 / 封面旋转 / 歌词滚动 / 搜索卡片；2.2.0 本地音乐 / 导入 / 已下载 / 设备歌词 / 账号库全部保留。
> - 同步协议不变（PC 会话为基准）；本轮只改 UI 手势与性能热路径。

> **2.2.2 更新重点（歌词 / 偏移 per-song + 同步提示弹窗开关）**：
> - **歌词修改 / 歌词偏移只属于当前这首歌，不是全局**：`chosenLyrics[song.id]`、`lyricOffsets[song.id]`、设备层 `deviceLyrics.{chosen,auto,offsets}[song.id]` 全按云盘 song id 存；每次切歌从本歌读偏移（无记录=0），点 ±0.5s 只改本歌，长按归零只写本歌 `offset=0`（updatedAt 刷新），换歌绝不沿用上一首的偏移。
> - **三端共享文件口径**：`lyrics[] {id,text,updatedAt}` / `lyricOffsets[] {id,offset,updatedAt}`，逐 id 独立按 `updatedAt` 较新者胜；无记录=默认（不表示删除）；正 offset = 歌词更早出现（`time=progress+offset/1000`，同 Android `pos+offset` / PC `positionMs+offsetMs`）；步进 ±500ms，clamp ±30000ms；`local:` 本机导入不写同步。
> - **镜像条件统一**：设备层（下载 / 导入）歌词 / 偏移 canonical；登录时**仅当当前账号云盘库仍含该 song id** 才镜像账号层参与共享同步（与 Android `inCloudLibrary` 一致；不以“收藏里有”作为镜像条件）；账号层不能覆盖设备层。
> - **同步提示弹窗开关**：设置 → 云同步 →「同步提示弹窗」（默认开；取代原「自动同步完成提示」）。关闭后自动 / 手动同步的进行中、排队、成功、失败 Toast 都不弹；同步、重试、`lastError` 与状态显示仍照常，设置页 / 在线调试仍可看。旧开关值沿用同一持久化字段。
> - 新增 per-song 合并 / 归零单测（`testLyricsAndOffsetsArePerSongAndResetScoped`；36/36）；`/status` 增 `playback.lyricOffsetFromStore` 与 `lyricOffsets / chosenLyrics / deviceLyricOffsets` 计数，便于真机核对换歌不串偏移。
> - **锁屏 / 通知中心歌词**：系统“正在播放”的 Artist（第二行）显示**当前歌词句**（无歌词 / 还没到首句回落歌手；原歌手保留在 AlbumTitle；完整歌词写 `MPMediaItemPropertyLyrics`）；只在换句时刷新（不 10Hz）。iOS 灵动岛 / 系统 Now Playing 没有点击回调 → 不能自定义点按跳转；追加 `MPNowPlayingInfoPropertyMediaType = audio` 做 best-effort（iOS 26 上媒体类型缺失可能导致点按回不了 App；不保证）。要做“点灵动岛深链”需 ActivityKit Live Activity + widgetURL，但 Apple 对现在播放类 Live Activity 有限制，本轮未做。
> - 2.2.1 的手势 / 流畅度 / 歌词搜索卡片 / 自动同步取消修复、2.2.0 本地音乐 / 导入 / 已下载 / 设备歌词 / 账号库全部保留。

> **2.2.1 更新重点（流畅度 / 手势 / 歌词搜索 / 自动同步）**：
> - **移除右上角「封面 / 歌词」按钮**：封面页轻点上半区或上滑进歌词；歌词页点空白（左右留白 / 上下空白）或顶部下滑回封面，点歌词文字跳句。点空白回封面修复：之前歌词行命中区覆盖整行宽度，点两侧留白被当成点歌词行；现在只有文字本身是跳句命中区，空白由背景点击回封面。
> - **封面转动不卡**：只旋转封面图层（阴影 / 高光 / 圆环静止），去掉每帧动态 shadow / 离屏重算；`TimelineView` 60Hz 上限；播放页打开时底层列表 / 播放条不再留在视图树里跟着 0.1s progress 刷新；播放页过渡改纯透明度；迷你碟片暂停时不再 60Hz 空转。
> - **歌词滚动不抖**：移除 ScrollView 上的渐变 mask（高开销离屏合成）；拖动歌词时暂停当前行扫光并跳过自动居中，松手恢复；扫光上限 60Hz；自动滚动不再和手势打架。
> - **底栏封面**：迷你封面 42→48pt，外圈进度描边约 2.5→1.4pt；进度环更细。
> - **歌词搜索（Android 式）**：歌曲 / 歌手两行输入；结果 1/N 大卡片左右滑；卡片内全部歌词，当前播放行实时高亮并自动居中（0.5s 刷新，与 Android 一致）；底部「使用 / 修改」+「没有满意的，我要求歌词」。已下载 / 本机导入歌曲同样走设备歌词层。
> - **自动同步修正**：`markSyncDirtyAndSchedule` / `scheduleSync` 不再 cancel 正在运行的 `syncNow`（之前会把在途请求打断成 `URLError.cancelled` → 弹「自动同步未生效：已取消」→ 失败重试）；运行中只置 `syncAgain`，由 defer 统一排下一轮；手动同步运行中只排队不取消；URL 取消不算失败、不写 lastError、不弹错，只在仍有脏改动时走正常退避重试。
> - 2.2.0 / 2.1.0 的全部功能保留。

> **2.2.0 更新重点（账号 / 本地音乐 / 已下载 / 设备歌词）**：
> - **导航与命名**：原「本地音乐」（云盘扫描库）改名「云盘音乐」并作为 tab 名；新增独立「本地音乐」页；抽屉固定顺序：**云盘音乐、我喜欢的、最近播放、本地音乐、已下载、已删除**。
> - **归属**：云盘音乐（`accounts/<key>/library.json`）、我喜欢的、已删除跟账号；已下载（`downloads.json` + `Documents/云盘音乐下载`）、本地音乐、设备歌词、最近播放为设备级，退出 / 换号仍保留、可看可播。旧全局 library 只迁移给上次登录的同账号，防串库；自动滚动缓存仍按账号。
> - **本地音乐 = 下载歌曲 + 本机导入 + 设备歌词**：列出已下载完成歌曲与导入音频（行标「已下载 / 本机导入」，带「歌词 / 配歌词」badge）；右上角「导入」用文件选择器把 mp3 / flac / m4a / wav 等拷入 `Documents/本地音乐`（文件 App 可见）；同名 `.lrc` 自动读取；长按换歌词 / 编辑 / 删除本机文件；可搜索、排序。
> - **已下载 = 下载管理 / 文件页**：保留下载中 / 暂停 / 失败 / 重试 / 删除文件与存储统计；不依赖当前账号库（换号 fallback 也能看能播）。
> - **下载歌曲配歌词**：下载完成自动抓歌词存设备层 + 同名 `.lrc`；换词 / 编辑 / 偏移归零写设备层（canonical，账号层不能覆盖）；登录且该 id 仍在当前账号库或收藏时，额外镜像账号 chosen / offset 参与共享同步；本机导入只走设备层。
> - **退出 / 换号入口**：欢迎页出现「本地音乐 / 已下载（本机 N 首）」，不登录即可播；页内「登录 / 换号」回登录页。
> - **最近播放**：设备级 `recent.json`；按当前云盘库 → 已下载 → 本机导入 解析，解析不到过滤。
> - 2.1.0 的手势 / 平滑扫光 / 底栏 / 播放页下方 / id-first 收藏排序全部保留。

> **2.1.0 更新重点**：
> - **封面页 / 歌词页手势对齐 Android**：封面页整个上半区轻点或上滑 → 歌词页；歌词页点某句跳到该句、点空白处或顶部下滑 → 回封面页（从歌词中间下滑仍只滚动歌词）；右上角「歌词 / 封面」按钮（2.2.1 起已按反馈移除）。
> - **扫光平滑**：播放进度每 0.1s 一次，扫光用 `TimelineView(.animation)` 按帧外推（最多 0.85s），不再 4Hz 一跳；封面页两行歌词、歌词页当前行、底部播放条歌词都生效。封面碟片旋转也改为 60Hz。
> - **底部播放条对齐 Android**：左侧旋转圆形封面 + 外圈进度描边（高亮为歌词颜色）；歌名 + 卡拉 OK 扫光歌词（无歌词回落「歌手 · 大小」）；上一首 / 播放 / 下一首改为 36 / 48 / 36 圆底按钮（播放为主题蓝）；去掉旧的顶部进度线。
> - **播放页下方对齐 Android**：进度条 + 右侧「当前/总长」一行；偏移只保留「歌词 -0.5s」「歌词 +0.5s」两个胶囊（长按任一胶囊归零，替代原来的中间偏移数值）；「换歌词 / 下载」改为两个等宽纯文字按钮；颜色 6 点；控制行改为 36 / 48 / 72 / 48 / 36 圆底玻璃按钮。
> - **「我喜欢的」排序**：固定按收藏时间 `addedAt` 新→旧（组内最大 addedAt），0 时间垫后；同时间按 `代表行 song id 字符串 → rawName → size → titleKey`（UTF-16 code unit，降序）稳定兜底（三端统一 id-first）；不受本地 sortMode 影响，搜索只过滤。**收藏匹配严格按 id**：有 `songId` 的收藏只认 id（同名同大小其他副本不再误判为已收藏）；只有缺 id 的旧收藏才回退同名+同大小；代表仍为组内最大 size 收藏版本、同 size 取更小 id。

## 相对 1.2 的改动（对齐手机 / 电脑两版）

- **全新界面**：深色 / 浅色 / 跟随系统；抽屉式导航（云盘音乐 / 我喜欢的 / 最近播放 / 本地音乐 / 已下载 / 已删除 / 设置）；云盘音乐与喜欢双分段、搜索、排序、当前歌曲居中定位；正在播放页有「封面页」与「歌词页」两态，圆形唱片旋转、歌词卡拉 OK 扫光、六色色卡、心形弹跳动画。
- **云盘曲库**：递归扫描根目录；分页 + 并发；`mp3 / flac / m4a / aac / wav / aif / aiff / alac / caf`，2–150MB；**扫描时边扫边出**——每读完一个文件夹就把已发现的歌实时放进列表，进度行显示「已发现 N 首 · M 个文件夹」；任一页失败自动恢复扫描前的旧曲库，不落盘；扫描进度、重试提示、详细日志。
- **在线调试（2.0.1）**：设置 → 在线调试，局域网 HTTP `:8899`；读取 `/status`、`/songs`（实时曲库）、`/logs`、`/session`，`/screenshot.png` 看当前屏幕；`POST /action/scan|sync|play|pause|resume|toggle|next|prev|seek` 可远程触发。默认开启，可关闭；详见 [docs/ONLINE-DEBUG.md](docs/ONLINE-DEBUG.md)。
- **自动整理 / 同名合并**：去掉 `[mqms2]`、`(1)` 等后缀；拆分歌手 / 歌名并纠正倒序；过滤课程、有声书等非音乐；同名且体积差 < 0.5MB 的重复版本自动合并；**「合并同名歌曲」默认开启**（开 = 同名合并，收藏版本优先；关 = 不同大小分别显示）。排序：默认（扫描顺序）/ 按歌名 / 按歌手 / 按文件大小。
- **播放**：AVPlayer + 自建 `AVAssetResourceLoader`（带 Cookie / UA / Referer，Cookie 只发给 `*.cloud.189.cn`）；下载 / 缓存优先，其次直链（`getFileInfo → getFileDownloadUrl 兜底 → 302 → CDN`）；403 / 失败自动刷新直链重试最多 2 次；顺序 / 随机 / 单曲循环；暂停时上一首 / 下一首自动播放；暂停时拖动或点击进度条自动播放；后台音频、锁屏 / 耳机控制、MPNowPlaying 封面。
- **播放记忆**：启动只恢复上次歌曲与断点（**不自动播放**）；关闭 / 断电重开继续；`最近播放` 最多 200 首并去重。
- **歌词**：自动匹配（网易云 / LRCLIB / QQ音乐 / 酷狗，多来源池按歌曲时长挑最吻合的一版）；30 天缓存、按账号保存；已听过的/改过的歌词切歌即出；换歌词（多来源搜索 + 完整预览）、手动编辑 LRC；**歌词偏移 ±0.5s**；歌词颜色 6 色；主题切换不重载歌词；歌词页自动居中；点击歌词行跳转。
- **云同步（标准 v2）**：`favorites + favoriteRemoved（取消收藏墓碑）+ lyrics + lyricOffsets + deleted（删除/恢复墓碑）` 全部写进云盘根目录同一份 `云盘音乐收藏名单-<时间>.json`，与手机 9.13+、电脑版共用；**永远先下载远端再逐项合并**（不是 dirty 直接覆盖）；0.7 秒防抖自动同步，启动 / 登录 / 扫描 / 回前台 / 每 2 分钟核对；失败 15s / 45s / 120s 重试；手动同步兜底；自动同步完成 Toast 开关；最新名单上传并经云盘回读确认后才删除旧名单。
- **删除 / 恢复**：从曲库删除（隐藏 + 清缓存 + 写墓碑），在「已删除」中恢复；随账号同步；恢复后重新出现在云盘音乐与收藏。
- **按账号缓存**：`accounts/<encryptAccount>/` 下保存该账号的**云盘曲库 `library.json`**、歌词、封面、自动缓存与自定义歌词 / 偏移；换账号互不可见、切回原账号不用重下；退出登录只清内存与登录态，不删缓存。已下载 / 本地音乐 / 设备歌词 / 最近播放为设备级，退出换号仍保留（详见 2.2.0）。
- **下载 / 滚动缓存**：4 路并发、2MB 分块、可暂停续传；自动缓存当前歌曲并预取下一首；默认上限 **150MB**（可在设置改 10–4096MB），超限自动淘汰最旧（保护正在播放）；手动下载单独存到「文件」App → 我的 iPhone → **云盘音乐 → 云盘音乐下载**，不参与淘汰；下载完成自动抓取歌词写设备层 + 同名 `.lrc`；设置里有完整缓存统计与分别清理。
- **设置**：显示设置提示、自动整理曲库、合并同名歌曲、预加载歌曲（滚动缓存）、歌曲缓存上限、已下载 / 已删除列表、主题、歌词颜色、账号与退出登录、云同步状态 / 立即同步 / 自动同步提示、诊断日志 / 详细日志 / 导出日志 / 清空日志、缓存统计与五个清理按钮、关于（免费工具 · 无广告 / 无会员 · 不接受商业合作）。
- **诊断日志**：`diag.log` 2MB + 2MB 滚动；设置里导出到「文件」App → 云盘音乐 → 云盘音乐日志，可分享；不含 Cookie、密码、完整直链。设置 → 在线调试还可通过局域网 HTTP 实时读取状态 / 歌单 / 日志 / 截图（见 [docs/ONLINE-DEBUG.md](docs/ONLINE-DEBUG.md)）。
- **图标**：与手机 / 电脑版统一的新图标（深色底 + 蓝色唱片 + 白色音符），全屏 1024 图标，无透明角。

## 界面预览

截图来自 iOS 模拟器（`-uiDemo` 演示数据：封面为生成的抽象图，歌词为演示占位歌词，不代表真实曲库内容）。完整 27 张见 [`docs/screenshots/`](docs/screenshots/)。

| 主界面（深色） | 正在播放（封面页） |
|---|---|
| ![主界面](docs/screenshots/01-main.jpg) | ![正在播放](docs/screenshots/03-player.jpg) |
| **歌词页（扫光 / 居中）** | **设置** |
| ![歌词页](docs/screenshots/04-lyrics.jpg) | ![设置](docs/screenshots/05-settings.jpg) |
| **我喜欢的** | **抽屉导航** |
| ![我喜欢的](docs/screenshots/02-favorites.jpg) | ![抽屉](docs/screenshots/07-drawer.jpg) |
| **浅色 · 正在播放** | **歌词搜索（2.2.1）** |
| ![浅色播放](docs/screenshots/08-light-player.jpg) | ![歌词搜索](docs/screenshots/24-lyric-search.jpg) |
| **已下载** | **已删除 / 可恢复** |
| ![已下载](docs/screenshots/10-downloaded.jpg) | ![已删除](docs/screenshots/11-deleted.jpg) |
| **搜索** | **欢迎 / 登录** |
| ![搜索](docs/screenshots/12-search.jpg) | ![欢迎](docs/screenshots/00-welcome.jpg) |
| **2.0.1 新增 · 扫描边扫边出** | **2.0.1 新增 · 在线调试** |
| ![扫描中](docs/screenshots/19-scanning.jpg) | ![在线调试](docs/screenshots/20-settings-debug.jpg) |
| **2.1.0 · 我喜欢的（按收藏时间）+ 新底部播放条** | **2.1.0 · 播放页下方（对齐 Android）** |
| ![底栏](docs/screenshots/21-main-playing.jpg) | ![播放页](docs/screenshots/03-player.jpg) |
| **2.2.0 · 本地音乐（下载 + 导入 + 歌词）** | **2.2.0 · 未登录 / 退出后的本地入口** |
| ![本地音乐](docs/screenshots/22-local-music.jpg) | ![本地入口](docs/screenshots/23-welcome-local.jpg) |
| **2.2.1 · 歌词搜索（Android 式卡片实时高亮）** | **2.2.1 · 播放页（右上按钮已移除，碟片只转封面层）** |
| ![歌词搜索](docs/screenshots/24-lyric-search.jpg) | ![播放页](docs/screenshots/03-player.jpg) |

更多：`00-welcome`、`06-settings-light`、`13-login`、`14-settings-library`、`15-settings-cache`、`16-settings-sync`、`17-settings-diagnostics`、`18-settings-about`、`19-scanning`（扫描边扫边出）、`20-settings-debug`（在线调试）、`21-main-playing`（我喜欢的 + 底部播放条）、`22-local-music`（本地音乐：已下载 + 本机导入 + 歌词）、`23-welcome-local`（退出后的本地入口）、`24-lyric-search`（Android 式歌词搜索大卡片实时高亮）。

## 环境与安装

- 系统：**iOS 16.0 或以上**，仅 iPhone 竖屏。
- IPA 为**未签名**。使用轻松签 / 爱思助手 / AltStore / Sideloadly 等你自己的签名方式导入并签名即可；签名完成后安装：
  1. 首次打开自签 App 若提示“未受信任的开发者”，去 **设置 → 通用 → VPN 与设备管理** 信任你的证书。
  2. iOS 16+ 若提示需要“开发者模式”，去 **设置 → 隐私与安全性 → 开发者模式** 打开并重启。
  3. 免费 Apple ID 证书 7 天过期需重签；企业证书被吊销需换证书重签。重签一般不会丢失 App 内数据（删除 App 才会）。
- 安装 App 后第一次打开：点 **登录天翼云盘** → 在网页里用账号密码 / 短信 / 扫码登录 → 登录成功会自动进入曲库并开始扫描。登录页的桌面登录框会自动放大；若没放大或想看图全页，点右下角「放大登录框 / 适应屏幕」（也支持双指缩放）；滑块验证按住拖动即可。

## 第一次使用

1. 登录：登录页沿用手机版的桌面登录页适配（只显示登录 iframe，滑块触摸桥接），登录成功自动进入曲库；登录态保存在本机，下次打开自动恢复。
2. 扫描：进入后若曲库为空会自动扫描；也可点右上角蓝色「扫描」重新扫描。扫描只读取天翼云盘**根目录及子文件夹**里的音频文件，过滤非音乐和超大/过小文件。**扫描时边扫边出**：每读完一个文件夹就把新发现的歌实时放进列表；若中途失败会自动恢复扫描前的旧曲库，可再扫描一次。
3. 播放：轻点列表中的歌即开始播放并进入「正在播放」；列表右侧可一键下载、点小心心收藏；长按歌曲可收藏 / 下载 / 删除等。
4. 歌词与播放页手势（对齐 Android）：在封面页轻点上半区（封面 / 标题 / 两行歌词 / 空白）或上滑 → 进入全屏歌词；在歌词页点某句歌词 → 跳到该句；点歌词空白处，或在歌词页顶部区域下滑 → 回到封面页（在歌词列表中间下滑仍只滚动歌词）；右上角「歌词 / 封面」按钮同样可切换。在正在播放页点「换歌词」可搜索其他版本，或点「编辑歌词」手动粘贴 LRC；「歌词 -0.5s / +0.5s」调整偏移，**长按任一偏移胶囊**可归零。
5. 同步：收藏、改歌词、调歌词偏移、删除 / 恢复都会在 0.7 秒后自动同步到云盘。只要手机和电脑登录的是**同一个天翼云盘账号**，就会共用同一份名单文件并自动合并。
6. 本地音乐 / 已下载（2.2.0）：**本地音乐** = 云盘手动下载的歌曲 + 本机导入音频（右上角「导入」，或把音频放进「文件」App → 我的 iPhone → 云盘音乐 → 本地音乐），行标「已下载 / 本机导入」，带设备歌词 badge；长按可换歌词 / 编辑 / 删除本机文件。**已下载** = 下载管理 / 文件（进度、暂停、重试、删除文件）。媒体与歌词都存本机，退出 / 换号仍保留；未登录欢迎页的「本地音乐 / 已下载（本机）」可直接进入播放。云盘音乐 / 我喜欢的 / 已删除跟账号走；最近播放设备级。

## 云同步（与手机 9.13+ / 电脑版共用）

- 云盘根目录 `folderId=-11` 的 **`云盘音乐收藏名单-<yyyyMMdd-HHmmss-SSS>.json`**（旧前缀 `云音乐收藏名单-*` 仍可读取并自动迁移）；只保留最新一份，上传成功并回读确认后才删除旧文件。
- 共享 JSON 字段（`format: 1`）：`favorites[]`、`favoriteRemoved[]`、`lyrics[]`、`lyricOffsets[]`、`deleted[]`。
- 合并规则：收藏按 `addedAt` 对 `removedAt`，**较新者胜、同一时刻删除优先**；歌词 / 偏移按 `updatedAt` 较新者胜（同时间内容不同则本地较新）；删除 / 恢复事件按 `deletedAt` 对 `restoredAt`，较新者胜、同一时刻删除优先。缺 `addedAt` 按 0，legacy 不凭空造时间。
- iOS 端完整实现 v2 的双向合并（含 `lyrics` / `lyricOffsets` 的上传与下发）。**没有**删除歌词的墓碑语义：清空自动歌词缓存不会删除已选歌词。
- 账号归属：名单位于登录账号自己的云盘根目录，按 `encryptAccount` 分目录保存本地歌词 / 封面缓存。
- 详细协议与双端对拍用例见 [`docs/SYNC-STANDARD-v2.md`](docs/SYNC-STANDARD-v2.md)。

## 数据位置（设备上）

App 沙盒（`Application Support/CloudMusic/`）：

```
settings.json                 设置
session.json                  登录 Cookie（仅本机）
library.json                  曲库（原始扫描结果，含已删除歌曲，展示时过滤）
favorites.json                当前账号收藏 + 取消墓碑
deleted.json                  当前账号删除 / 恢复墓碑
sync_state.json               同步状态（owner / dirty / lastFile / lastError…）
chosen_lyrics.json            ★ 每账号：自定义歌词
lyric_offsets.json            ★ 每账号：歌词偏移
accounts/<encryptAccount>/    ★ 每账号：meta/*.lrc、cover/*.img、audio/<id>.<ext>
logs/diag.log                  诊断日志（2MB 滚动）
download_parts/                下载分块临时目录（自动清理）
```

「文件」App → 我的 iPhone → **云盘音乐**：

```
云盘音乐下载/      手动下载的歌曲（原文件名；重名时加 _<id前6位>）
云盘音乐日志/      导出的诊断日志
```

> 退出登录会清除本机收藏、删除记录、曲库与登录态；**不会**删除按账号保存的歌词 / 封面 / 自动缓存和手动下载。云盘里的同步名单也不会删除。

## 从源码构建 / 自己出包

仓库已配好 GitHub Actions（`.github/workflows/build.yml`）：push 到 `main` 或手动 `Run workflow` 即触发；步骤为生成 Xcode 工程 → Release 构建未签名 App → 跑逻辑单测 → 打包 IPA → 上传 Artifact。

本机需要 macOS + Xcode 16（或只推 GitHub 让它编）：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project CloudMusic.xcodeproj -scheme CloudMusic \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
# 跑纯逻辑单测（macOS 上，不需要模拟器）
xcodebuild test -project CloudMusic.xcodeproj -scheme LogicTests \
  -destination 'platform=macOS' -derivedDataPath build-tests \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

产物：`build/Build/Products/Release-iphoneos/CloudMusic.app` → 放进 `Payload/` 后 zip 成 `.ipa` 即未签名包。当前 GitHub 构建的 IPA 存在 Actions Artifact **`CloudMusic-unsigned-ipa`** 中，并同步放到本仓库 `dist/`。

## 测试

- `Tests/LogicTests.swift`：文件名清理 / 歌手歌名拆分 / 版本词 / 非音乐；同名合并与收藏优先规则；4 种排序；LRC 解析（多时间标签、offset、空行）；当前行 / 扫光进度；同步 v2（收藏墓碑、重收藏、相同时间删除优先、远端新增不被 dirty 覆盖、歌词 / 偏移 updatedAt、删除恢复墓碑、legacy list 字段、文件名匹配等）。
- 每次 Actions 构建都会跑 `LogicTests`（macOS 上直接执行，无需模拟器）；测试失败则不出包（可看 `CloudMusic-build-logs` Artifact）。
- 真机 / 真实云盘登录、播放、同步、下载的验证需要你自己的天翼云盘账号与签名环境。

## 已知限制 / 与参考版本的差异

- iOS 沙盒无法像电脑版那样自选任意下载 / 缓存目录；下载目录固定在「文件」App 的「云盘音乐下载」，可在系统「文件」里访问、分享。
- iOS 没有桌面歌词、悬浮窗、窗口拉伸 / 托盘这些桌面概念；对应能力由**锁屏 / 控制中心 Now Playing + 后台音频**承担。
- 没有移植「联网纠正文件名顺序 / 读音频内嵌标签补全歌手」；自动整理只按文件名规则（与电脑版“自动整理曲库”的基础规则一致）。
- 没有“导入 Cookie”入口：登录走内嵌天翼云盘网页登录（手机版同款）；若登录页改版导致登录框适配失效，需要更新 `LoginFixJS`。
- 天翼云盘接口属于网页版逆向接口，官方不维护；接口或 Web 登录页变化、账号 IP 校验（Cookie 绑定 IP）都可能导致需要重新登录。
- 「清空歌词缓存」只删自动缓存的 `.lrc`；已选歌词（chosen）与同步的歌词不会被误删。
- 收藏页的“手动同步”仅在自动同步未生效时兜底；手动同步始终会显示结果。
- 播放网络流与后台自动缓存会同时占用带宽（缓存当前 / 预取下一首）；如网络不稳，可在设置里关掉「预加载歌曲（滚动缓存）」。
- 局域网调试服务、Android 的“新版播放引擎（ExoPlayer）”“桌面歌词”等平台特性未在 iOS 保留。
- 需要 iOS 16+；iPhone 竖屏。

## 目录结构

```
Sources/
  App.swift                入口 / RootView / 启动页
  AppModel.swift           状态中心：登录、设置、页面、显示计划、持久化
DebugServer.swift        局域网在线调试 HTTP 服务（:8899，状态/歌单/日志/截图/动作）
  AppModel+Library.swift   扫描、排序、收藏、删除 / 恢复、最近播放
  AppModel+Player.swift    AVPlayer 播放、队列/模式、恢复断点、远程控制、NowPlaying
  AppModel+Lyrics.swift    歌词加载/缓存/换歌词/偏移/颜色
  AppModel+Sync.swift      v2 同步调度、合并、上传、重试
  AppModel+Downloads.swift 手动下载、自动缓存、统计与清理、日志导出
  CloudClient.swift        天翼云盘接口（列表 / 直链 / 下载 / 上传签章 / 删除）
  CryptoSupport.swift      AES-ECB、HMAC-SHA1、RSA-PKCS1、MD5、百分号编码
  StreamLoader.swift       AVAssetResourceLoader（带鉴权头的流）
  AudioDownloader.swift    4 路分块下载器（暂停/续传）
  LyricProviders.swift     四个歌词来源 + 按歌曲时长选版本
  CoverStore.swift         按账号封面缓存 + 网易云搜索
  Models.swift             数据模型（收藏 / 墓碑 / 删除事件 / 设置 / 统计）
  Logic/                   纯逻辑：SongName/Organizer、LyricsLogic、SyncLogic（可单测）
  UI/                      Theme、MainScreen、NowPlayingView、SettingsView、
                           LyricSearchView、WelcomeLogin
Tests/LogicTests.swift     逻辑单测
Assets.xcassets/           新 AppIcon、Logo、AccentColor
project.yml                XcodeGen 工程描述
.github/workflows/build.yml 云构建流水线
```

## 小提示

- 「我喜欢的」按当前合并设置显示；开启「合并同名歌曲」后同名收藏合并为一行（优先保留收藏版本）。
- 长按歌曲可看更多操作（收藏 / 下载 / 删除下载 / 从曲库删除）。
- 歌词页点一行歌词可跳到那一句；进度条在暂停时拖动 / 点击会直接开始播放。
- 「已下载」可用于离线：只要下载完成的文件还在，播放优先走本地。
- 同步文件被手机或电脑更新后，iOS 回到前台或每 2 分钟会再核对；也可到「设置 → 云同步 → 立即同步云端数据」。

## 隐私

App 只访问你自己的天翼云盘账号（登录、列目录、取直链、上传 / 删除同步名单）以及网易云 / LRCLIB / QQ音乐 / 酷狗这些公开歌词与封面接口。登录 Cookie 只保存在本机，只发送给 `*.cloud.189.cn`；诊断日志不上传，且不含 Cookie / 密码 / 完整直链。没有统计、广告或第三方 SDK。

**在线调试**：设置 → 在线调试会在本机监听 `0.0.0.0:8899`，同一 Wi-Fi 的电脑可读取状态 / 歌名 / 日志 / 截图并触发扫描、同步、播放。它不返回 Cookie 值、密码或完整下载地址；**默认开启**，不需要调试时请关闭；不要在不信任的 Wi-Fi 下开启。首次开启会请求 iOS「本地网络」权限。详见 [docs/ONLINE-DEBUG.md](docs/ONLINE-DEBUG.md)。

## 版本

- **2.1.0 (30)** · 2026-12-20：对齐 Android 的封面/歌词页手势；帧级平滑扫光；底部播放条改为旋转碟片（外圈进度）+ 扫光歌词 + 圆底按钮；播放页下方改为 Android 布局（一行进度/时间、两个偏移胶囊、文字工具行、玻璃圆底控制行）；「我喜欢的」按收藏时间新→旧（三端统一 id-first tie-break）。
- **2.2.4 (44)** · 2026-12-20：同步上传前重读最新名单并按 id 再合并（≤3 轮，latest 稳定才上传；重读后无需上传走 no-upload；期间本机改动保持 dirty）；远端较新歌词 / 偏移后立即重载当前歌（含仅 offset 变化 → 当前句 / 底栏 / 锁屏歌词）；PC 同步基准定稿；schema 未变。
- **2.2.3 (43)** · 2026-12-20：云盘音乐 ↔ 我喜欢的左右滑切换；正在播放左缘右滑按层级返回（歌词→封面→首页）；性能：真机日志 + 全代码审查后修点设置 / 上下滑卡顿（0.1→0.25s tick、progress 按页降频 0.25/0.5/0.75s、缓存统计后台枚举、设置页跳过 buildPlan + LazyVStack、同步无变化不 rebuild、暂停抓精确位置、~1s 落盘）。
- **2.2.2 (42)** · 2026-12-20：歌词修改 / 偏移严格按 song id 存储与同步（无全局默认、归零仅本歌）；三端 `lyrics[] / lyricOffsets[]` 按 id + updatedAt 合并；设备层仅当当前云盘库含 id 时镜像账号层；设置 → 云同步新增「同步提示弹窗」总开关（关闭全部同步 Toast，同步仍运行）；per-song 单测 36/36；`/status` 增 per-song 偏移诊断；**锁屏 / 通知中心“正在播放”第二行显示当前歌词**（无歌词回落歌手）；NowPlaying 声明 media type audio 做 iOS 26 点按回 App 的 best-effort（灵动岛系统卡片无可自定义点击回调）。
- **2.2.1 (41)** · 2026-12-20：移除播放页右上角「封面 / 歌词」按钮（手势 + 点空白仍可切换）；歌词空白点击修复（行命中只覆盖文字）；封面碟片只旋转封面层 + 去掉每帧动态阴影 / 60Hz；歌词滚动去 mask、拖动暂停扫光与自动居中；播放页时底层列表 / 底栏不驻留；底栏迷你封面 42→48、进度描边变细；Android 式歌词搜索大卡片实时高亮；自动同步取消不再当失败（不再 cancel 在途 syncNow、不弹「已取消」）。
- **2.2.0 (40)** · 2026-12-20：抽屉定序与改名（云盘音乐 / 我喜欢的 / 最近播放 / 本地音乐 / 已下载 / 已删除）；云盘曲库按账号存储 + 旧库安全迁移；新增本地音乐页（已下载 + 本机导入 + 设备歌词 / 同名 .lrc / 导入 / 编辑 / 搜索）；已下载降为设备级下载管理与文件；下载完成自动配歌词，设备歌词层 canonical 并镜像账号 chosen / offset；欢迎页退出/未登录本地入口；最近播放设备级解析。
- **2.0.2 (22)** · 2026-12-20：修复 ATS 配置（去掉 `NSAllowsArbitraryLoadsInWebContent`，恢复 `NSAllowsArbitraryLoads`）→ 修复真机「自动同步未生效：…App Transport Security policy requires…」；在线调试服务在回前台 / 网络切换导致 `NWListener` DefunctConnection 时自动重建（最多 5 次）。
- **2.0.1 (21)** · 2026-12-20：扫描边扫边出（逐文件夹增量刷新，失败恢复旧曲库）；新增局域网「在线调试」HTTP 服务（状态 / 实时歌单 / 日志 / 截图 / 扫描·同步·播放动作），设置里可开关。
- **2.0.0 (20)** · 2026-12-20：iOS 原生重写（对齐手机 9.17.0 / 电脑 1.0.0 功能 + 同步标准 v2）。
- 1.2.0 (12) · 2026-12-11：旧原型（云盘登录 + 扫描 + 播放 + 歌词雏形）。
