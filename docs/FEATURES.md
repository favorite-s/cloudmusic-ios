# 功能对照：手机版 9.17.0 / 电脑版 1.1.0 → iOS 2.3.10

> **2.3.10 新增 / 修复**：搜索编辑「收起键盘」按钮/点空白/左缘右滑/系统收键盘监听；启动 rebuild 正则缓存 + 去掉 2 次重复 rebuild。 聚合在线搜索：脚本并行竞速+磁盘缓存+预加载、增量结果、9s provider 超时；在线结果显示大小 MB（估算标「约」）。
>
> **2.3.9 新增 / 修复**：搜索提交式输入（打字不碰 model/列表、编辑中卸载重列表/暂停进度、新增搜索按钮/键盘搜索/失焦应用、预计算索引）。
>
> **2.3.8 新增 / 修复**：同步未变化快路径（只 list 一页）/ 本地改动跳过下载、上传并行与列表 pageSize 100、重复触发合并、启动/回前台/关播放页/B 让路、仅变化写盘；云盘音乐页同步状态胶囊（同步中/已同步 HH:mm，可点手动同步）。
>
> **2.3.7 新增 / 修复**：账号同步过滤设备歌曲（下载/本地导入/在线试听歌词/offset/chosen 仅设备层，收藏仍账号）；同步前只补空迁移；mergeSameName 默认 true（显式 false 保留）；含 2.3.6 搜索输入与整理。
>
> **2.3.6 新增 / 修复**：搜索输入局部 draft/focus + 160ms 防抖 + 只过滤预建 base；上传时间戳 `_YYYYMMDD[_HHMMSS]` / 纯数字 `_N` 后缀归自动整理（不误杀 9277 正常歌名，原合并照旧）；Android 已收口径。
>
> **2.3.5 新增 / 修复**：歌词四源综合打分（歌名/歌手/版本/真实时长）+ 来源内并发 + 3 分钟缓存；自动匹配弱时回退重排、旧 auto 缓存后台升级；扫光 60ms 换行、底栏每帧换行+扫光、最后一句 4s。
>
> **2.3.4 新增 / 修复**：页面切换 0.24s 轻滑淡入过渡（前进/返回方向）；滑动/滚动期间暂缓 progress 发布；底栏与播放页 play 图标居中（去掉手动 offset）；其它图标审计正常。
>
> **2.3.3 新增 / 修复**：设置返回复用缓存（dirty 标记，未改动不 rebuildDisplay）；设置页前台完全不发布 progress（锁屏/后台恢复 0.25s）；列表 1.0s + 扫光外推 1.15s。
>
> **2.3.2 新增 / 修复**：主页预建双页 + 原生分页（对齐 Android ViewPager2）；设置打开去隐式大列表动画 + 设置页不挂 PlayerBar；列表 0.75s / 设置 1.0s 进度发布；免费声明定稿「免费工具 · 无广告 / 无会员 · 不接受商业合作」并清旧词。
>
> **2.3.1 新增 / 修复**：主页左右滑不再误触播放；设置 / 子页左缘右滑返回；B 轻量刷新后台化 + folderId 缓存 + 仅首页 + 10s 节流；列表 progress 0.75s；LX 搜索并行（App 9.6s→2.2s）+ 90s 缓存 + 保留结果；搜索页去提示词；撤旧支持入口与二维码（关于改免费工具 · 无广告 / 无会员 · 不接受商业合作）。
>
> **2.2.4 新增 / 修复**：同步上传前重读云盘最新名单并按 id 再合并（latest 变化重试 ≤3 轮、稳定才上传；重读后无需上传走 no-upload；期间本机改动保持 dirty / syncAgain）；远端较新歌词 / 偏移后立即 reload 当前歌（仅 offset 变化也强制刷新当前句 / 底栏 / 锁屏）；PC 同步基准定稿、schema 未变。
>
> **2.2.3 新增 / 修复**：云盘音乐 ↔ 我喜欢的左右滑切换（横向主导）；正在播放左缘右滑返回（歌词→封面→首页，同系统返回层级）；真机日志 + 全代码审查修设置 / 滚动卡顿（0.1→0.25s tick、progress 0.25/0.5/0.75s 按页降频、缓存统计后台枚举、设置页跳过 buildPlan + LazyVStack、同步无变化不 rebuild、暂停精确 currentTime、1s 落盘）；同步协议不变。
>
> **2.2.2 新增 / 修复**：歌词修改 / 歌词偏移严格 per-song（song id；不是全局；切歌独立加载、归零仅本歌；`lyrics[]` / `lyricOffsets[]` 逐 id + updatedAt 合并；`pos+offset`；±500ms、clamp ±30000ms；设备层仅当前云盘库含 id 时镜像账号层）；设置 → 云同步新增「同步提示弹窗」总开关（关闭全部同步 Toast；同步 / 重试 / 状态仍照常）；per-song 单测；`/status` 增 per-song 诊断字段。
>
> **2.2.1 新增 / 修复**：移除播放页右上「封面 / 歌词」按钮；歌词空白点击回封面（行命中只覆盖文字）；封面碟片只转封面图层（阴影静止 / 60Hz）、歌词滚动去 mask / 拖动暂停扫光与自动居中、播放页时底层不驻留；底栏迷你封面 48 + 细进度描边；Android 式歌词搜索大卡片（1/N、实时高亮、自动居中、使用/修改/我要求歌词）；自动同步不再 cancel 在途 `syncNow`（不再误报「已取消」）。
>
> **2.2.0 新增**：本地音乐 = 云盘下载 + 本机导入 + 设备歌词；已下载 = 下载管理 / 文件（设备级）；云盘音乐 / 我喜欢的 / 已删除跟账号，已下载 / 本地音乐 / 设备歌词 / 最近播放跟设备；云盘库按账号存储；下载歌曲自动配歌词 + 设备层 canonical；退出 / 换号未登录本地入口。2.1.0 的封面/歌词页手势、帧级平滑扫光、底部播放条、播放页下方布局与 id-first 收藏排序都保留。下表主要为 2.0.1 功能对照，2.1.0 / 2.2.0 变更见文末。

来源：`session-9568d98d-…`（手机版 9.9.x→9.17.0 迭代）、`session-c2123ab8-…`（电脑版）、
`cloudmusic-grok/CURRENT.md` / `RELEASE-20261219.md` / `SYNC-STANDARD-v2.md`、`cloudmusic-pc/README.md` / `使用说明.txt`。

## 一、账号与登录

| 参考版本行为 | iOS 2.2.0 |
|---|---|
| 天翼云盘网页登录，桌面 UA + 登录 iframe 适配 + 滑块 touch→mouse 桥 | ✅ WKWebView + 同样的 `login_fix.js` 移植 |
| 登录成功自动进入曲库 | ✅ 页面完成 → DOM 判断登录表单消失 → 自动 `getUserBriefInfo` 验证 → 进入 |
| 登录态持久化、过期提示重新登录 | ✅ Cookie 存本机；启动时校验；`InvalidSessionKey` 时清登录态并提示 |
| `encryptAccount` 作为稳定账号 key | ✅ 用于 `accounts/<key>/` 分目录 |
| 退出登录清收藏 / 删除 / 曲库 / 登录态，保留账号缓存 | ✅ 同标准 v2 §6 |
| 导入 Cookie（电脑版有） | ➖ iOS 无入口，走网页登录（手机版同款） |

## 二、曲库

| 参考版本行为 | iOS 2.2.0 |
|---|---|
| 递归扫描 `folderId=-11` 根目录与子目录、分页、并发 | ✅ 4 文件夹并发、每目录 60/页、最多 200 页 |
| 扫描失败不覆盖旧曲库；空结果处理 | ✅ 任一页失败 → 恢复扫描前的旧曲库并提示；不落盘 |
| 扫描时边扫边出（2.0.1 新增，按用户要求） | ✅ 每读完一个文件夹就把已发现的歌实时放进列表；进度行显示已发现首数 / 文件夹数；失败恢复旧曲库 |
| 音频扩展 + 2–150MB 限制 | ✅ 按 iOS AVPlayer 支持格式：mp3 / flac / m4a / aac / wav / aif / aiff / alac / caf |
| 清理 `[mqms2]`、`(1)` 等后缀 | ✅ `SongName.clean` |
| 歌名 / 歌手拆分、前导序号倒序纠正 | ✅ `SongName.split` |
| 过滤课程 / 有声书 / 评书等非音乐 | ✅ `SongName.isNonMusic`（整理开启时） |
| 同名定义：忽略 Live / 现场版 / 括号版本说明 / 歌手写法 | ✅ `versionBase` + `norm` |
| 同名且体积差 <0.5MB 自动合并（0.5MB 容差） | ✅ |
| 「合并同名歌曲」独立开关，默认开启；开=全合并、关=不同大小分开；收藏版本优先 | ✅ 默认 true；组内收藏优先，否则最大 |
| 4 种排序：默认扫描顺序 / 歌名 / 歌手 / 文件大小 | ✅ 本地化排序 + 自然数字 |
| 搜索（歌名 / 歌手 / 文件名） | ✅ 全列表页 |
| 列表当前歌定位、返回定位、切换页面定位、居中 | ✅ `ScrollViewReader` + 代表行映射；自动切歌不跳列表 |
| 已听过的/改过的歌词切歌即出 | ✅ chosen → `.lrc` 缓存 → 才联网 |
| 长按删除/恢复/下载/收藏 | ✅ 长按 context menu |
| 自动加载下一批 / 接近底部 | ✅ LazyVStack 自动虚拟化全部 669+ 条；无需分页按钮 |
| 自动整理联网纠正 / 内嵌标签读取 | ➖ 未移植（仅文件名规则），见 README 已知限制 |
| 标签/联网纠正歌名歌手（NameFix） | ➖ 同上；保留 `Song.artist/title` 字段便于后续加 |

## 三、播放

| 参考版本行为 | iOS 2.2.0 |
|---|---|
| 云盘流播放、直链解析、多路兜底 | ✅ `getFileInfo.downloadUrl` → `getFileDownloadUrl` 兜底 → 手动 302 → CDN |
| 仅向 `*.cloud.189.cn` 发 Cookie | ✅ `CloudClient.isCloudHost` + `StreamLoader` 只在云盘 host 带 Cookie |
| 本地缓存 / 下载优先 | ✅ 手动下载 → 自动缓存 → 网络流 |
| 断流 / 403 重试 | ✅ 刷新直链最多 2 次并恢复原进度 |
| 预加载下一首直链 / 缓存 | ✅ 预取下一首 URL；预加载开启时后台下载当前 + 预取下一首 |
| 顺序 / 随机 / 单曲循环 | ✅ 随机带历史（上一首可回退） |
| 暂停时上一首 / 下一首自动播放 | ✅ |
| 暂停时点击 / 拖动进度条自动播放 | ✅ 进度条提交 → `seek(resumeIfPaused: true)` |
| 播放页点击歌词跳转（保持暂停） | ✅ `seek(resumeIfPaused: false)` |
| 后台播放 / 媒体键 / 锁屏信息 | ✅ `UIBackgroundModes: audio`；MPRemoteCommandCenter；NowPlaying 封面/标题/进度；来电打断恢复 |
| 启动恢复歌曲 + 断点，不自动播放 | ✅ `playback.json`；恢复后播放器未创建，点播放才起播 |
| 每 1 秒保存、退出/断电记忆 | ✅ 节拍保存 + 暂停/跳转/切歌/切后台/终止时保存 |
| 最近播放（去重、最多 200） | ✅ 播放/恢复时记录 |
| 新版 ExoPlayer 开关 | ➖ iOS 用系统 AVPlayer（对应平台最优） |
| 桌面歌词 / 窗口拉伸 / 托盘 | ➖ 桌面端概念，不适用 iOS；对应锁屏 Now Playing |
| 歌词 / 封面缓存按账号 | ✅ `accounts/<key>/{meta,cover}` |
| 自适应刷新率 | ✅ 交给 ProMotion / 系统；SwiftUI 动画原生高刷 |
| 通知栏封面 / 心形在右（Android 通知卡片） | ➖ iOS 由系统 Now Playing 承载 |

## 四、歌词

| 参考版本行为 | iOS 2.2.0 |
|---|---|
| 自动歌词：网易云 / LRCLIB / QQ / 酷狗 多来源池，按歌曲时长挑最吻合 | ✅ 4 来源并发 + 按时长/结尾时间挑选 |
| 自动缓存 30 天、按账号存；切歌秒出 | ✅ `.lrc` 文件 + mtime TTL 30 天；缓存先显示 |
| 已选 / 修改歌词优先且不自动覆盖 | ✅ `chosenLyrics[id]` → 永不自动覆盖 |
| 手动换歌词：多来源、多版本、完整预览 | ✅ 搜索 + 卡片 + 展开完整歌词 |
| 手动编辑歌词（保存后使用） | ✅ LRC 编辑器；校验至少带时间标签且 ≥2 句 |
| 歌词偏移 ±0.5s，按歌保存，随名单同步 | ✅ `lyricOffsets[]`（ms） |
| 歌词颜色 6 色，全页 / 底栏 / 播放页联动 | ✅ 6 色；扫光 / 已唱行 / 底栏 / 色卡 |
| 逐字扫光按文字宽度；当前行居中；点击行跳转 | ✅ `KaraokeText` + `ScrollViewReader` + 行点击 |
| 切深浅色不重载歌词、不抖动 | ✅ 颜色为动态色，切主题不触 `loadLyrics` |
| 歌词页首帧即时居中 | ✅ onAppear 三次对齐（0 / 40ms / 160ms）无动画定位 |
| 歌词来源厂商不显示在播放页 | ✅ 只在搜索卡片上展示来源 |
| 歌词同步（手机端完整双向合并） | ✅ 与手机同规则；本地较新 / 独有 → 上传 |
| 清空歌词缓存 | ✅ 只删 `.lrc` 自动缓存；chosen 保留 |

## 五、收藏 / 删除 / 同步（v2）

| 参考行为 | iOS 2.2.0 |
|---|---|
| 云盘根目录唯一名单 `云盘音乐收藏名单-*.json`，旧前缀迁移 | ✅ 识别并优先最新；上传新名 `云盘音乐收藏名单-…` |
| `favorites[]` + `addedAt` | ✅ |
| `favoriteRemoved[]` 墓碑；新收藏清墓碑；较新者胜、相同删除优先 | ✅ `SyncLogic.merge` |
| `lyrics[]` / `lyricOffsets[]`：`updatedAt` 新者胜；相同时间内容不同本地新 | ✅ |
| `deleted[]`：`deletedAt` / `restoredAt`，较新胜、相同删除优先 | ✅ |
| merge-first：每次先下载远端再合并 | ✅ |
| needsUpload = legacy / dirty / 列表差异 / 歌词偏移补传 / 删除补传 | ✅ |
| 先落本机（dirty=true）→ 上传 → 回读确认 → 才删旧文件；失败保留 dirty | ✅ |
| 0.7s 防抖 + 启动 / 登录 / 扫描 / 回前台 / 2 分钟自动 | ✅ |
| 失败 15 / 45 / 120 秒重试；手动作兜底 | ✅ 最多 3 次 |
| 自动同步 Toast 开关；手动始终显示结果 | ✅ |
| 最新名单名 / 时间 / 错误状态可见 | ✅ 设置 → 云同步 |
| 删除 / 恢复随账号同步 | ✅ 保留完整 raw library，用事件过滤显示 |
| 退出 / 换号清收藏墓碑删除 sync；账号缓存保留 | ✅ |
| 首次接入先合并、不以空覆盖远端 | ✅ |
| PC 仅透传 lyrics/offsets | ✅ iOS 完整消费并回传（同手机） |
| 账号归属 = 登录账号自己的云盘目录 | ✅ |

## 六、下载 / 缓存 / 设置

| 参考行为 | iOS 2.2.0 |
|---|---|
| 手动下载：进度、暂停、继续、重试 | ✅ 4 路 2MB 分块，断点续传；失败重试 3 轮 |
| 下载面板 | ✅ 「已下载」顶部下载管理卡片 + 行内进度环 |
| 下载目录 / 缓存目录可选 | ➖ iOS 沙盒：下载固定到「文件」App → 云盘音乐 → 云盘音乐下载 |
| 自动滚动缓存当前歌曲 + 下一首 | ✅ |
| 默认 150MB，可设 10–4096MB；超限淘汰最旧；当前播放保护 | ✅ |
| 下载缓存与自动缓存分开统计 / 清理 | ✅ |
| 缓存统计：歌词 / 封面 / 歌曲 / 下载 / 日志 / 合计 | ✅ 设置实时统计 |
| 清空 5 类缓存 | ✅ 分别确认；只清对应目录 |
| 预加载开关 | ✅ |
| 显示设置提示开关（第一项） | ✅ 默认开；隐藏所有 hint |
| 自动整理 / 同名合并 / 已下载 / 已删除 / 缓存上限 | ✅ |
| 主题：深 / 浅 / 跟随系统 | ✅ |
| 自动同步提示 / 手动同步 / 状态 | ✅ |
| 诊断日志 / 详细日志 / 导出 / 清空 | ✅ 2MB + 2MB 滚动；导出到「文件」→ 云盘音乐 → 云盘音乐日志；ShareLink |
| 旧支持入口 / 二维码（本地资源） | ❌ 2.3.1 起撤下：设置/抽屉入口、弹窗与二维码全部移除；仅保留免费工具说明 |
| 退出登录 | ✅ |
| 关于 / 版本 | ✅ 2.2.0 (40) |
| 开屏广告/隐私页/更新 | ➖ 无广告、无更新检查；自签版手动覆盖安装 |
| 在线调试（2.0.1 新增，iOS 替代 Android 的 adb 调试） | ✅ 设置 → 在线调试：局域网 HTTP `:8899`；`/status`、`/songs`、`/logs`、`/session`、`/screenshot.png`；`POST /action/scan|sync|play|pause|resume|toggle|next|prev|seek`；可关闭 |

## 七、界面（用户反馈里提到的细节）

- 主界面：大标题 + 菜单 + 排序 + 蓝色「扫描」胶囊；搜索框；云盘音乐 / 我喜欢的分段；带序号、封面、歌手/大小、下载、心形的列表；当前行高亮 + waveform；底部悬浮播放条（2.1.0：旋转圆形封面 + 外圈进度描边、歌名 + 帧级扫光歌词、36/48/36 圆底按钮）。
- 正在播放（2.1.0 对齐 Android）：封面页整个上半区轻点或上滑 → 歌词页；歌词页点某句跳转、点空白处或顶部下滑 → 回封面页；右上角「歌词 / 封面」按钮；标题 / 歌手 / 大小；两行歌词预览（帧级平滑扫光）；进度条 + 右侧「当前/总长」；两个偏移胶囊（长按归零）；换歌词 / 下载等宽文字；6 色卡；36 / 48 / 72 / 48 / 36 圆底玻璃控制行。歌词页：全屏居中滚动、当前行扫光、已唱行着色、可点歌词跳转、切歌后自动居中。
- 动效：页面切换 spring；封面页 ↔ 歌词页 0.26s 淡入；抽屉滑入；心形弹跳；播放按钮缩放；toast 从顶部滑入；列表定位 easeInOut 0.38s；主题动态色即时切换。没有转场快照闪烁。
- 深 / 浅色：自适应色板；浅色下文字、卡片、阴影、歌词色板均单独适配。
- 抽屉：Logo、账号卡片、5 个音乐库入口（数量）、设置、外观三态切换、版本。
- 设置：分卡（提示开关、账号、外观、曲库与播放、缓存与存储、云同步、诊断与日志、在线调试、关于），与手机版的设置项对齐且按 iOS 习惯重新排版。
- Toast / 空状态 / 扫描中 / 搜索无结果 / 下载管理 / 删除确认 / 缓存上限面板 / 日志导出面板 / 歌词搜索 / 歌词编辑器。

## 八、有意不做 / 暂缺

- 桌面歌词、悬浮窗、窗口拉伸与圆角、托盘、安装器目录选择、热更新：桌面 / Android 平台特性。
- 自动联网纠正歌名 / 读音频标签：见 README「已知限制」。后续可在 `Song.artist/title` 上接 NetEase lookup。
- 网页缓存清理按钮：iOS 不单独清 WebKit 缓存（避免清掉登录）；登录态单独管理。
- 歌词删除墓碑 / 恢复自动歌词：协议未定义删除，保持手机版语义（chosen 不自动过期）。
- 多选、歌单、均衡器、睡眠定时：手机 / 电脑版也未包含，不在本次范围。

## 九、iOS 2.1.0 新增（本次用户反馈）

- **扫描边扫边出**：`scan()` 每处理完一个文件夹的结果就 `songs = 已发现列表; rebuildDisplay()`；顶部「正在扫描… 已发现 N 首 · M 个文件夹」实时变化；原列表先清空、失败恢复旧曲库快照；登出 / 会话失效时中止扫描并恢复；完成才写 `library.json`。扫描中「我喜欢的」空列表也显示扫描占位而不再显示“还没有收藏”。
- **在线调试**：`DebugServer.swift`（Network.framework + NWListener，端口 8899）；设置卡片显示运行状态与地址、可复制；`NSLocalNetworkUsageDescription` + `_cloudmusic._tcp` Bonjour；`/status` 暴露扫描 / 播放 / 同步 / 缓存 / 设置；`/songs` 返回边扫边出的实时列表；`/logs` 返回诊断日志；`/screenshot.png` 截当前屏幕；`POST` 动作可远程触发扫描 / 同步 / 播放控制。文档见 `docs/ONLINE-DEBUG.md`。
- **验证**：模拟器新增 `19-scanning`（边扫边出 UI）与 `20-settings-debug`（在线调试卡片）；CI 从 runner 通过 `127.0.0.1:8899` 真实访问 App 内 HTTP 服务，验证 `/status`、`/songs`、`/logs`、`/screenshot.png`、`POST /action/play`，并上传 `screenshots/debug/` 证据。详见 `docs/VERIFICATION.md`。

## 十、iOS 2.1.0 更新（用户反馈：手势 / 扫光 / 下方 / 我喜欢的排序）

- **播放页手势（对齐 Android）**：封面页整个上半区轻点或上滑（垂直主导、>36pt）→ 歌词页；歌词页行内 `highPriorityGesture` 点句 seek；点空白处 / 顶部 290pt 内下滑 → 回封面页（中间下滑仍滚动歌词）；右上角按钮保留；全部带轻触反馈。
- **扫光平滑**：模型 progress tick 0.25→0.1s；新增 `SmoothKaraokeText`：`TimelineView(.animation)` 每帧按“上次 progress + 经过时间”外推（max 0.85s），暂停不外推；用于封面页两行歌词、歌词页当前行、底部播放条歌词；封面 / 迷你碟片 30→60Hz、迷你碟片 24°/s。
- **底部播放条（对齐 Android）**：`MiniDiscCover`（42pt 圆形封面 + 24°/s 旋转 + 外圈进度环，环色=歌词色）；歌名 15；第二行帧级扫光歌词，无歌词回落「歌手 · 大小」；按钮 36/48/36 圆底（播放主题渐变）；去掉旧顶部进度线；圆角 22。
- **播放页下方（对齐 Android）**：`PlayerSeekBar` 改成进度条 + 右侧 `当前/总长` 一行；偏移仅两个胶囊（移去中间数值；长按任一胶囊归零 + Toast）；工具行换歌词 / 下载为等宽纯文字（无图标、无圆点）；颜色 6 点；控制行 36/48/72/48/36 圆底玻璃按钮（模式图标用 sub 色）。
- **「我喜欢的」排序**：`LibraryOrganizer.orderFavorites` 显示层排序（不改 JSON）：组内最大 addedAt 降序 → 0 时间垫后 → 同 ts 按 UTF-16 code unit 降序 `代表行 song id 字符串 → rawName → size → titleKey`；代表仍为组内最大 size 收藏版、同 size 取较小 id；不受本地 sortMode 影响；搜索仅过滤。
- **严格 id 收藏匹配**：`SyncLogic.favoriteMatched` 改为「有非空 songId → 只认 id；缺 id 的旧收藏才按 name+size 回退」；修掉同名同大小多副本被误判已收藏（favoriteMatched 50→33），连带修正心形、bestFav 代表、组内 max addedAt 与排序。与 Android 严格 id 语义对齐。
- **三端对齐**：与 Android / PC 会话确认 id-first 最终版；Android 按 `songTitleKey` 分组键、PC `groupingTitleKey` 仅作最后兜底；固定样本对拍（见 `docs/VERIFICATION-2.1.0.md`）。

## 十一、iOS 2.2.0 更新（账号归属 / 本地音乐 / 已下载 / 设备歌词）

- **导航定序**：原「本地音乐」（云盘扫描库）→「云盘音乐」（tab 也改名）；新增独立「本地音乐」页；抽屉固定顺序：**云盘音乐、我喜欢的、最近播放、本地音乐、已下载、已删除**。
- **账号归属**：`AppPaths.libraryFile(key)` → `accounts/<key>/library.json`；`applyAccountIdentity` 加载对应账号库；退出保留文件、清内存；旧全局 `library.json` 仅迁移给上次登录的同账号（`previousKey == key`），防换号串库；新登录 / 无库自动扫描。我喜欢的 / 已删除仍 owner + 云同步；自动滚动缓存仍按账号。
- **设备级资料**：`downloads.json` + `Documents/云盘音乐下载`（已下载）；`Documents/本地音乐`（导入音频）；`local_lyrics.json`（DeviceLyricsState：chosen / auto / offsets，设备歌词层）；同名 `.lrc` 旁路；`local_covers/`（设备封面副本）；`recent.json`（最近播放）。退出 / 换号不删；欢迎页「本地音乐 / 已下载（本机 N 首）」→ `LocalOnlyRoot`（无需登录，仅本地音乐 / 已下载，可播；「登录 / 换号」返回欢迎页）。
- **本地音乐**：`downloadedDoneSongs() + localSongs`，默认下载新→旧再导入；行标「已下载 / 本机导入」；行尾「歌词 / 配歌词」badge；轻点播放（`localAudioURL`：下载 → 导入 → 账号缓存 → 网络）；长按换歌词 / 编辑、删除下载文件或本机导入文件。
- **导入本机音频**：`LibraryPage` 右上「导入」→ `.fileImporter`（UTType.audio + 各扩展名；多选）；`importLocalMusic` 安全作用域拷贝到 `Documents/本地音乐`，同名 `.lrc` 一并拷贝；`refreshLocalMusic` 递归扫描、稳定 `local:<md5(相对路径)>` id；同名 `.lrc` 种子到设备 auto；文件 App 可见；`deleteLocalSong` 删音频 + .lrc + 设备歌词 + 最近播放项。
- **已下载**：仅云端手动下载的完成记录；保留 activeDownloadsPanel（下载中 / 暂停 / 失败 / 重试 / 取消）与 done 列表；`downloadedSong(for:)` 对当前账号库 fallback（不依赖当前账号 library）；删除文件 / 清缓存；设备级。
- **下载歌曲配歌词**：`finishDownload` → `prepareDeviceLyricsAfterDownload`：先 `migrateAccountLyricsToDeviceIfNeeded`（账号 chosen / 最新缓存 / offset 只补空不覆盖），否则后台 `LyricProviders.fetchBest`（duration 0）→ 设备 auto + `.lrc`；`applyAccountIdentity` 时为所有 done 下载补迁；`loadLyrics` 对 `isDeviceOwnedSong`（下载 / 导入）优先设备 chosen → 设备 auto（30 天）→ 自动抓；`storeAutoLyric` 写设备层 + `.lrc`；`useChosenLyric` 写设备 chosen + `.lrc`；`adjustLyricOffset` / `resetLyricOffset` 写设备 offsets；仅登录且当前账号库或收藏仍含该 id（非导入）时镜像账号 chosen / offsets 并 `markSyncDirtyAndSchedule`；`reloadCurrentLyricsFromStore` / `migrateAll...` 保证账号层不覆盖设备层。
- **最近播放**：`recentDisplaySongs(activeSongs:)` 解析顺序：当前云盘 active → 已下载 done → 本地导入；再按 name+size fallback；云盘项仍套 plan rep；解析不到过滤；`rebuildDisplay` `.recent` 使用它。`restorePlaybackIfNeeded` 也能恢复设备级下载 / 导入歌曲。
- **其他**：`DeviceLyricsState` Codable 容错；`DebugServer /status` 增 `localSongs / localMediaCount / localOnlyMode / deviceLyricsChosen / deviceLyricsAuto / deviceLyricsOffsets / hasDeviceMedia`，`pageName` 加 `localMusic`；封面 `CoverStore` 增加 `local_covers` 设备副本（空账号也能缓存 / 读）；`onAppBecameActive` 本地音乐页刷新导入目录。
- **验证**：35/35 单测；模拟器 24 屏（新增 `22-local-music`：下载 + 本机导入 + 歌词 badge + 底栏；`23-welcome-local`：退出后本地入口）；在线调试烟测版本 2.2.0。详见 `docs/VERIFICATION-2.2.0.md`。

## 十二、iOS 2.2.1 更新（流畅度 / 手势 / 歌词搜索 / 自动同步）

- **移除顶栏切换按钮**：`NowPlayingView.topBar` 去掉右上「封面 / 歌词」Capsule，仅保留左上退出与居中标题；封面页点上半区 / 上滑进歌词，歌词页点空白 / 顶部下滑回封面，点文字跳句（手势不变）。
- **歌词点空白回封面**：根因是 `LyricRowView` 外层 `.frame(maxWidth:.infinity)` + `.contentShape(Rectangle())` 把整行宽度（含左右留白）都变成点句命中区。现在 Tap 手势只挂在文字 Group 上（contentShape 在 frame 之前），`LyricRowView` 增加 `onTap`；`lyricsScroll` 在 VStack 上加透明背景 `contentShape + onTapGesture(closeLyricsPage)`（并保留 ScrollView 的 onTapGesture），行外空白 / 两侧留白 / 上下空白都能回封面。
- **封面旋转卡顿**：`SpinningDisc` 改 `TimelineView(.animation(minimumInterval: 1/60, paused: !isPlaying))` + `baseAngle / anchorDate`（暂停停在当前角，恢复续转）；只对封面 Image 做 `rotationEffect`，圆环 / 高光 / 模糊阴影全部静止（旧的 shadow+blur 随整个合成层每帧离屏重算）；外层动态 `.shadow` 移除；`angle(at:)` 纯函数，无 60Hz @State timer。
- **歌词滚动抖动**：移除 ScrollView 的渐变 `.mask`（高开销离屏合成）；`NowPlayingView` 新增 `isUserScrolling`（由 lyricsPage 的 `simultaneousGesture` onChanged/onEnded 维护）→ 拖动时给当前行 `isPlaying=false` 暂停 60fps 扫光、`onChange(currentLine)` 跳过自动居中；松手恢复；`SmoothKaraokeText` 的 TimelineView 上限 60Hz（默认 ProMotion 可能 120Hz）；自动滚动保持 0.34s easeInOut，只在当前行变化时触发。
- **底栏**：`MiniDiscCover` 42→48pt（`PlayerBar`），外圈进度描边 `max(1.4, side * 0.03)`（原 2.5）；暂停时 timer 不再写 `lastTick`（避免 60Hz 空转重绘）；`localCover` 设备副本逻辑不变。
- **播放页不驻留底层**：`LoggedInRoot` / `LocalOnlyRoot` 在 `isPlayerPresented` 时不再把 `LibraryPage` / `PlayerBar` 留在视图树里（否则 0.1s progress、底栏扫光、迷你碟片、1137 首列表会一起刷新）；`NowPlayingView` 过渡从 scale+opacity 改为纯 `.opacity`；关闭后列表重建并 `locateCurrentIfPossible` 定位当前。
- **歌词搜索（Android 式）**：`LyricSearchView` 重写：
  - 顶部「歌曲」「歌手」两行输入 + 搜索；
  - 结果 `TabView(.page)` 左右滑（1/N）；`LyricPreviewCard` 大卡片显示来源 / 标题 / 结尾时间 / 时长吻合或差值；卡片内 `TimelineView(.periodic 0.5s)` 用 `LyricsLogic.index` 高亮当前播放行并 `ScrollViewReader.scrollTo(center)`（未播放该歌则“仅预览”）；
  - 底部「使用」「修改」（等宽大按钮）+「没有满意的，我要求歌词」；编辑器加 `onSaved`，保存后连同搜索页一起关闭；修改 / 要求歌词会优先带出设备层 chosen/auto → 账号 chosen → 缓存；
  - 保留 `-uiLyricDemo` 固定演示结果 + `24-lyric-search` 截图；真实搜索仍 `LyricProviders.searchAll`，`searchSeq` 防竞态。
- **自动同步**：
  - 根因：`markSyncDirtyAndSchedule()` 无条件 `syncRetryTask?.cancel()`；`scheduleSync()` 无条件 `syncDebounceTask?.cancel()`。而 `syncNow` 正运行在 debounce/retry Task 里 → 同步进行中改收藏 / 歌词 / 偏移会把网络请求 cancel → `URLError.cancelled`（“已取消”）→ catch 写 lastError、弹「自动同步未生效：已取消」、scheduleSyncRetry。
  - 修复：`scheduleSync` 先判 `syncIsRunning` → 只置 `syncAgain` 并 return（不 cancel 任何任务）；`markSyncDirtyAndSchedule` 仅 `!syncIsRunning` 时 cancel retry；`requestManualSync` 先判 running（排队），否则再 cancel 挂起任务并手动执行；`syncNow` 手动分支仅在非 running 时清理；defer 统一 `syncAgain → scheduleSync(0.3)`。
  - 新增 `isSyncCancellation`（CancellationError / URLError.cancelled / NSURLErrorCancelled / 文案含 cancelled）；catch 中取消类不写 lastError、不弹错、不刷普通错误 Toast；仅在脏改动时走既有 15/45/120s 退避重试。
- **演示 / 验证**：`DemoSupport` 增 `lyricsearch` + `lyricSearchDemoResults`（3 张卡，时长 267/252/241，第一张 267 与目标吻合）；`ui-snapshots.yml` 新增 `24-lyric-search`（-uiLyricDemo -uiDebugServer）并断言 2.2.1；25 屏。详见 `docs/VERIFICATION-2.2.1.md`。

## 十三、iOS 2.2.2 更新（歌词 / 偏移 per-song 三端口径 + 同步提示弹窗开关）

### 13.1 歌词 / 偏移按 song id，不是全局
- iOS 存储：`chosenLyrics: [String: LyricRecord]`、`lyricOffsets: [String: OffsetRecord]`（账号层）；`deviceLyrics.chosen/auto/offsets: [String: ...]`（设备层）。全部 key = 云盘 song id；本机导入 key = `local:<md5>`（只设备层）。
- 播放：`startPlayback` / `restorePlaybackIfNeeded` / `loadLyrics` 都按当前歌 `offset(for:)` 载入；`lyricOffsetMs` 仅是**当前歌**的 UI 缓存；`stopPlayback` 清 0。无记录 = 0；上一首的 offset 不会带到下一首。
- 调整：`adjustLyricOffset` 只写 `[currentSong.id]`；`resetLyricOffset` 只写当前歌 `offset=0`（updatedAt=now）；`useChosenLyric(song:)` 只写该 song.id；`LyricSearchView` / `LyricEditorView` 的保存都带打开时的 `song`。歌词搜索卡片只在 `isCurrentTarget` 时用当前 `progress + lyricOffsetMs` 高亮，非当前歌「仅预览」。
- 设备层镜像：`shouldMirrorDeviceLyric` 改为**仅 `songs.contains(id)`（当前账号云盘库）**；移除了旧 `favorites` 条件，与 Android `inCloudLibrary(sid)` 一致；`local:` 永不镜像；账号层不能覆盖设备层（`loadLyrics` 设备歌只读设备层；`reloadCurrentLyricsFromStore` 设备歌只读设备层）。
- 同步 JSON（三端共用）：`lyrics[] {id, text, updatedAt}` / `lyricOffsets[] {id, offset, updatedAt}`；按 id 独立合并，updatedAt 较新者胜（同 ts 内容不同 → 本地较新）；无记录=无/0，不表示删除。
- 统一语义：正 offset = 歌词更早出现：iOS `time = progress + offset/1000`；Android `pos + offset`；PC `effective = positionMs + offsetMs`；步进 ±500ms；clamp **±30000ms**（iOS 已 ±30000；Android 下一构建加同样 clamp；PC ±15000 上限由 PC 改为 ±30000 或至少不阻挡）；重置写 per-song 0 记录（updatedAt 刷新）。
- 单测：`SyncLogicTests.testLyricsAndOffsetsArePerSongAndResetScoped` — A 的偏移归零（较新）覆盖远端 A +500；B 的 -500 与其歌词完全不受影响；结果保留 2 首歌词 / 2 条 offset。**36/36**。
- `/status` 诊断：`playback.lyricOffsetMs`（当前）、`playback.lyricOffsetFromStore`（当前歌实际 store 值）、`playback.lyricOffsets` / `chosenLyrics` / `deviceLyricOffsets` 计数。
- 三端协作：Android 会话已确认 per-song / 仅 `inCloudLibrary` 镜像 / 归零写 `.off` 0 + updatedAt / `LyricSync` 按 id；clamp 正在加入。PC 会话已收到审计：PC 对云盘歌仍用全局 `settings.lyricOffsetMs`，且 `favoritesSync.js` 的 lyrics/lyricOffsets 仅透传未合并 → 已请其改为 per-song + 按 id/updatedAt 合并 + 仅库镜像（待 PC 回最终改完/对拍）。

### 13.3 锁屏 / 通知中心歌词 + 灵动岛点按
- `AppModel+Player.updateNowPlayingInfo`：锁屏 / 通知中心 / 控制中心系统 Now Playing 第二行（Artist 位）在有当前歌词句时显示**当前歌词**；无歌词 / 未到首句回落 `displayArtist`；`AlbumTitle` 保留歌手；`MPMediaItemPropertyLyrics` 写完整歌词（锁屏不显示，兼容表层）；`MPNowPlayingInfoPropertyMediaType = MPNowPlayingInfoMediaType.audio`（iOS 26 系统卡片点按回 App 的 best-effort hardening）。
- `AppModel+Lyrics.updateCurrentLine`：仅在 `currentLine` 变化 / `force` 时调用 `updateNowPlayingInfo`（不是 10Hz）；换歌 / seek / 调偏移 / 换歌词 / 自动歌词到达都会刷新；无歌词时回落歌手。
- 灵动岛：系统 Now Playing（`MPNowPlayingInfoCenter` 驱动），第三方没有点击回调 / deep link；点按只展开控制。自定义“点灵动岛打开 App”需要 ActivityKit Live Activity + `widgetURL` / `Link`，但 Apple 对 now-playing 类 Live Activity 有限制，本轮不做；已与用户说明“不是 App 不支持，是系统卡片没有可编程点击”。
- 模拟器无法看锁屏 / 通知中心；真机复测见 VERIFICATION-2.2.2 §5。

### 13.2 设置 → 云同步 → 「同步提示弹窗」总开关
- 旧 `自动同步完成提示` 改名为 **「同步提示弹窗」**（持久化仍用 `autoSyncToast`，兼容已有开关值，默认 true）。
- `AppModel+Sync.showSyncToast(_:isError:)` 统一 gate；`settings.autoSyncToast == false` → 任何同步 Toast 都不弹：
  - `requestManualSync` 运行中排队；
  - `syncNow` 未登录 / 正在同步 / 手动完成 / 手动失败 / 自动上传成功 / 自动失败；
  - 自动同步重试、`lastError`、`syncStatusShort/Line`、`/status.sync` 全部照常更新（只是不弹）。
- 「当前歌曲已从其他设备删除」属于同步合并后的数据丢失警告，不是同步状态提示，保留（不在此开关内）。
- 设置提示文字更新：「关闭后这些同步提示全部不弹。同步、失败重试与错误状态仍照常运行，设置页 / 在线调试仍可看同步状态。」
- 文档：README / 使用说明 / FEATURES 同步更新。

## 十四、iOS 2.2.3 更新（左右滑 / 左缘返回 / 设置与滚动卡顿）

### 14.1 手势
- `LibraryPage` `.simultaneousGesture(libraryTabSwipe)`：`DragGesture(minimumDistance:24, coordinateSpace:.global)`；`page == .library && !isLocalOnlyMode`；`abs(dx) > max(64, abs(dy)*1.5)`；local 左滑→favorites；favorites 右滑→local；Haptic + spring(0.32,0.86) `setLibraryTab`；上下滚仍归 ScrollView。
- `NowPlayingView` 根 `.simultaneousGesture(DragGesture(minimumDistance:18, coordinateSpace:.global))`；`isEdgeBackSwipe`：`startLocation.x <= 36 && translation.width > 64 && abs(width) > abs(height)*1.4`；歌词页 → `closeLyricsPage()`（回封面）；封面页 → `dismissPlayer()`（回首页）。和各页已有上滑 / 下滑 / 点句 / 点空白手势条件互斥。

### 14.2 性能（真机日志 + 全代码审查）
- 现场（2.2.2 build 42，671 行、播放中）：`/status` 播放中；日志同时有 cache done 23.8/59.3MB + trim、2 分钟 sync（一次 remote 等待 14s 后 no upload needed）、14:43 网络失败重试成功；progress 10Hz 一直在跑。
- 修复：
  - `AppModel+Player` timeObserver 0.1→0.25s；`handleTick` 发布节流：`minInterval = isPlayerPresented ? 0 : (page == .settings ? 0.75 : 0.5)`；`lastProgressPublishAt` 记录；`playbackSaveCounter >= 4`（~1s）；`startPlayback` 清零节流；`pause()` 先读 `player.currentTime()` 写 progress/currentLine 再停，避免降频造成断点 / 锁屏歌词滞后。
  - `rebuildDisplay`：`page == .settings` 直接清空 visible 并 return（不 buildPlan / 过滤 / 收藏排序）；离开设置时 `selectPage` 重建。`SettingsView` 卡片容器 `LazyVStack`。
  - `refreshCacheStats`：`cacheStatsTask?.cancel()` → `Task.detached(priority:.utility)` 用 `AppPaths.fileStats(in:extensions:)` 枚举 meta(lrc)/cover(img)/audio/downloads；`Task.isCancelled` 可中断；`await MainActor.run` 且 `accountKey == key` 才写入；相同 stats 不重复赋值。新增 `AppPaths.fileStats`。
  - `syncNow`：`displayChanged = favoritesChanged || removedChanged || deletedChanged`；仅它才 `rebuildDisplay()`；歌词 / 偏移变化只 `reloadCurrentLyricsFromStore()`；无变化不做事。
  - 逐项审查并保留 2.2.1/2.2.2 的：封面只转图片 / 阴影静止 / 60Hz、歌词滚动去 mask + 拖时暂停扫光、播放页覆盖时底层列表 / 底栏不驻留、MiniDisc 暂停不写 state、`updateNowPlayingInfo` 仅换句刷新、锁屏当前歌词、async 扫描 / 下载 / 缓存。
  - 仍保留在主线程但很小：`trimAudioCache`（audio 数个文件）、`savePlaybackState`（~1s 一次）、播放页 0.25s 进度；`refreshLocalMusic` 仅本地音乐页 / 回前台。
- 验证：日志无 FPS；通过真机日志事件时序 + 代码级热点修复；真机体感需装 2.2.3 确认。详见 `docs/VERIFICATION-2.2.3.md`。

## 十五、iOS 2.2.4 更新（同步对拍收尾：上传前重读 + 当前歌词即时刷新）

- 用户指定 **PC 会话为同步基准**；PC 121/121 单测 + 22 项安装版 A/B 探针；Android 待最终回执。iOS 2.2.4 按 PC 两点补齐，schema 未改。
- **上传前重读最新**：`latestSyncCandidate(_:)` 统一选 latest；`applyMergedSyncResult(_:)` 首轮 / 重读共用；`syncNow` `needsUpload` 时上传前循环 ≤3 轮：重列根目录 → latest 的 id/name 与 mergedLatest 不同 → 下载最新 → 与当前本机 merge（含首轮结果 / 期间改动）→ apply → 再判 needsUpload；latest 稳定才上传。重读后无需上传走 no-upload；上传后删除旧名单用最后 fresh candidates；snapshotChangedAt 在循环后取，期间本机改动继续 dirty + syncAgain；日志 `pre-upload re-read`。不拿第一次旧 extras 覆盖别端新改动。
- **远端较新歌词 / 偏移 → 当前即时刷新**：`applyMergedSyncResult` 的 `lyricsChanged || offsetsChanged` → `reloadCurrentLyricsFromStore()`；重写 reload：`lyricOffsetMs = offset(for: cur)`；设备歌只读 device 层；账号歌 chosen → 缓存；无论是否加载到新歌词都 `updateCurrentLine(force:true)` → 当前句 / `updateNowPlayingInfo` 锁屏第二行即时更新；不切歌。仅 offset 变化也覆盖。设备层不被账号层覆盖。
- 不变确认：offset 读写全用 `lyrics.song.id` / `currentSong.id`；`local:` 不写共享；无 chosen 删除墓碑；tie=local；仅当前云盘库含 id 镜像；±500 / ±30000 / pos+offset / 归零写 0；无 schema 改动。
- 验证：构建 #50596567031 success；36/36 单测；25 屏截图 run #50596740850（2.2.4，UI 与 2.2.3 相同）；烟测；真机双端并发测试待用户。详见 `docs/VERIFICATION-2.2.4.md`。
