# 验证记录 · 云盘音乐 iOS 2.3.5（歌词搜索 / 自动匹配综合打分 / 扫光对齐 Android）

- 日期：2026-12-20
- 仓库：https://github.com/favorite-s/cloudmusic-ios；测试分支 `lx-sources`（**未 tag、未 push main、未发布**；2.3.5 未发布）
- 版本：**2.3.5 (50)**；不改同步 schema
- 前序：2.3.4 页面过渡/滑动暂缓 progress/play 图标居中；2.3.3 设置返回缓存复用；2.3.2 原生分页；2.3.0 LX + B。

## 0. 用户反馈（2.3.4 真机）

> “优化一下歌词搜索，和自动匹配的歌词，就是扫光感觉没有安卓那边准确。”

拆成三件事：① 换歌词（手动搜索）排序/体验；② 自动匹配歌词的准确性；③ KTV 扫光/换行时间相对 Android 的误差。

## 1. 对照 Android（`cloudmusic-grok`）

- `PlayerActivity.java` 歌词循环 `handler.postDelayed(this, 60)`：**每 60ms** 用 `PlayerService.position() + offsetMs` 重新 `indexAt()` 换行 + `paintKaraoke(index, pos+offset)`；
  - 扫光比例：`(posMs - start) / (nextLine.ms - start)`；**最后一句 `end = line.ms + 4000`**（固定 4 秒）；
  - 歌词页当前行 `SweepTextView` 裁切、封面两行 `SweepLineView` 都用这个比例。
- `KaraokeText.java`（首页底栏）：150ms `barTick` + 速度外推 ≤160ms + 逐帧 `postInvalidateOnAnimation`；当前行/颜色连续推。
- `PlayerActivity.fetchBestLyric / pickBestByDuration`：四来源池（网易、LRCLIB、QQ、酷狗）→ 先「歌手+歌名」→ 空了再「仅歌名」→ 「去 Live/现场版等版本词」→ **只按 歌词最后一句时间 vs 歌曲时长 挑**；所以同名 Live/翻唱/伴奏、错歌手但时长接近的版本可能排前。
- 手动换歌词 `LyricSearchActivity.search`：同四来源；网易 5 个、QQ 3 个、酷狗 3 个候选**串行**抓歌词；结果只按列表顺序，没有综合排序。

## 2. 2.3.5 改动

### 2.1 综合打分：`Sources/Logic/LyricMatchLogic.swift`（新，纯逻辑）
- `Score = 歌名 0.42 + 歌手 0.22 + 版本 0.12 + 真实时长 0.24`：
  - **歌名**：先去 `feat.`、`SongName.versionBase`（去掉末尾括号版本/Live/伴奏 等后缀）→ 小写去标点空白；完全相同 1.0；包含关系 0.70~0.97；其余按编辑距离相似度。
  - **歌手**：按 `/ 、 , & ; feat. ft. with` 拆成多歌手集合；完全相同 1.0；目标歌手全部命中但候选多带合作歌手 ≈0.84；部分命中 0.3~0.74；完全错歌手 0.12；目标歌手未知时不扣分。
  - **版本**：正则抽版本词：live/现场/演唱会、伴奏/instrumental/纯音乐、remix、dj、cover/翻唱、acoustic、ringtone/铃声、女声/男声、粤语/国语、钢琴/吉他、升/降调、加速/慢速、完整版、剪辑/片段；相同=1；目标未写而候选是 Live/伴奏等 → 0.25；目标明确而候选缺失 → 0.35；部分重叠按 Jaccard。
  - **时长**：候选优先用平台**真实时长**（网易 duration ms、QQ interval s、酷狗 duration ms、LRCLIB duration s）；差 ≤1.5s =1.0，15s 以上=0，中间线性；只有最后一句时间时留 4s 尾巴余量；目标时长未知（未播放/下载前）不扣分。
- **去重**：`lyricTextKey` 忽略时间标签/元数据/空白大小写，同一份词不同时间轴只留综合分最高的一条。
- 手动搜索 & 自动匹配共用此评分。

### 2.2 换歌词搜索
- `LyricProviders.searchAll`：四来源并发不变；**每个来源内部候选歌词也并发抓**（网易 5、QQ 3、酷狗 3；以前串行）→ 并发度提升；
- 结果按上述综合分排序（不再只按时长），最多 24 条；卡片 `1/N` 顺序即匹配度；
- 来源补齐真实时长（网易 `duration` ms；QQ `interval` s；酷狗 `duration` ms；LRCLIB 已有）；卡片「结尾」→ **「时长」**（有真实时长时）；`✓ 时长吻合` 用真实时长差；「按歌名 / 歌手 / 版本 / 时长综合排序」提示；预览高亮刷新 0.5→0.25s；
- 同 query **3 分钟候选缓存**（查询/歌名/歌手为 key；≤24 条）；重开同一首/同词不重复打四来源；搜索后自动匹配也会命中同一缓存。

### 2.3 自动匹配
- `fetchBest`：
  1. 先 `歌手 + 歌名` 拿候选 → 综合评分；
  2. 若 **无结果 / 总分<0.70 / 歌手分<0.55 / 歌名分<0.75**（弱匹配）→ **并发**补齐：
     - 仅歌名（有歌手时）
     - 去掉 Live/现场版 等版本词的基础歌名（带歌手 + 仅基础歌名）
     - 每次仍用原目标歌名/歌手/时长评分，合并去重后重排；
  3. 取总分最高；都不完美也返回最高分（Android 同思路），用户仍可「换歌词」；
- 返回 `LyricBestMatch { result, score }`；日志 `[lyric] auto ok <歌> source=<源> score=<0.xx> lines=<n>`；
- **旧 auto 缓存后台重排**：旧版（只按时长）缓存的 auto 词首次播到先照常显示，同时在后台按新评分重抓；成功则无缝替换并记录 `lyricMatcher.v2.<songId>`；失败保留旧词且 10 分钟内不重复重试；**手动 chosen 永不覆盖**；新抓到的 auto 立即打标。已下载/本机导入设备层 auto 同样处理；`prepareDeviceLyricsAfterDownload` 也走新评分。
  - 这样不用清缓存/重装，老歌的自动匹配也会逐步升级；用户手动选过的歌词保持不变。

### 2.4 扫光 / 换行对齐 Android
- **iOS 旧问题**：
  1. AVPlayer periodic 观察器 **0.25s**；播放页换行/当前行只能每 0.25s 才更新 → 最多晚 250ms；
  2. 底栏当前行由父视图按 progress 发布频率计算（2.3.3/2.3.4 列表页 **1.0s**）→ 底栏换行最晚晚 1 秒，扫光靠外推；
  3. 最后一句 `sweepProgress` 用 `max(duration, start+5)` 当 span（Android 固定 4 秒）→ 尾奏长时最后一句扫得比 Android 慢；
  4. 首页底栏虽用 TimelineView 做扫光，但 `text/lineIndex` 是父级传入的，换行滞后 1s，且卡在拖动/滚动暂停 progress 时更明显。
- **2.3.5**：
  - 观察器 **0.25s → 0.06s**（对齐 Android 60ms 歌词循环）；**progress 发布仍节流**：播放页 0.25s（+换行当拍强制一次），列表 1.0s，设置前台冻结，拖动/滚动暂缓 — 高频 tick 只用于卡换行，不会 16Hz 让整个 AppModel/列表重算（旧 0.1s 卡顿根因已由发布节流隔离）；
  - 播放页可见（`isPlayerPresented`）时每 tick 用 `sec + 歌词偏移` 求 `LyricsLogic.index`：换行立即 `currentLine` 变化 + `updateNowPlayingInfo()`，并在该拍**强制发布一次 progress** 作为新扫光锚点 → 换行/扫光起算最晚 ~60ms（旧 250ms）；封面两行/歌词页当前行/自动滚动/锁屏歌词同步受益；
  - **首页底栏**新增 `SmoothKaraokeLine`：把「当前哪句 + 扫光比例」移进自己的 `TimelineView(.animation 60fps)`，每帧按最近锚点 + 经过时间求 `index` 与 `sweep`；父级仍只 1.0s 发布 progress，但底栏换行/扫光每帧自己算、不牵动整个列表（Android 150ms tick + 外推的等价/更细）；
  - **最后一句 span 改固定 4s**（`LyricsLogic.sweepProgress`），与 Android `line.ms + 4000` 一致；
  - 进度落盘计数 `4×0.25s` → `17×60ms`（仍 ≈1s）；暂停/拖进度/改偏移/切歌重新锚定逻辑保留；`SmoothKaraokeLine` 在暂停/seek/offset/lyrics 变化时 reanchor；外推上限 1.15s 保留（列表页 1.0s 锚点连续）。
- 说明：iOS 无逐字 LRC（QRC/KRC）解析；Android 也是行级比例，本轮的差异主要来自换行/锚点更新频率、最后一句 span、底栏换行滞后；均已对齐。

## 3. 验证（2.3.5）

### 3.1 构建 / 单测
- 构建：**#50621490928**（commit `54d37c6`，分支 `lx-sources`）**success**，**43/43 单测**（原 38 + 新增 `LyricMatchLogicTests` 5 个 + 扫光最后一句断言 2 条）；IPA **2,413,141 字节** SHA-256 `cde10c685c832a63cfb09985ef9d050769c72b469db134820baa1c81ff00072c`；zip 2,400,491 字节 SHA-256 `5528794637d99b5417773c0cc70b2748f00c3ea20e93fc09c57c5f55a970ad11`（测试包，不发布）。
- 新增单测：
  - `testExactStudioBeatsLiveAndWrongArtist`：studio 1.00 > Live；错歌手 0.12 明显降分；
  - `testTargetLivePrefersLiveVersion`：目标 Live 时 Live 版 > studio；Live/现场版 同 token；
  - `testDurationRealAndEndTimeFallback`：真实时长差 31s → duration <0.2；无真实时长退回 endTime 仍 >0.9；目标未知不惩罚；
  - `testTitleArtistVersionHelpers`：多歌手/标题版本归一化；
  - `testLyricTextKeyIgnoresTimestampsAndWhitespace`：去重 key 忽略时间标签。
- 快照：**#50621496135**（commit `54d37c6`）**success**，**27 屏**；`24-lyric-search.png` 显示「按歌名 / 歌手 / 版本 / 时长综合排序」与「时长 4:27」（v2.3.5 (50)）；`03-player.png` / `04-lyrics.png` 正常；LX 烟测 17/17、晴天 27 条 1535ms、qs 320k m4a 试听 2570ms `isPlaying=true` `error=""`。
- 歌词探针（build run **#50621935580** @`8da7e16`，仅新增 Tools/workflow 探针，不改 App 代码；job `lyric-probe` success）真实四来源结果：
  - 晴天 / 周杰伦 / 269s：search 5 条 5866ms → top1 **LRCLIB 晴天 周杰伦 duration 270 total=1.00**；同页前 5 的 RyaVocal、GYBeat 女声版、舟子均排在后面；auto = LRCLIB 1.00；
  - 青花瓷 / 周杰伦 / 239s：search 5 条 5244ms → top1 **LRCLIB 青花瓷 周杰伦 239 total=1.00**；李文豹 Live、错歌手许嵩 庐州月、酷狗错位（title=周杰伦 artist=青花瓷）均后排；auto LRCLIB 1.00；
  - 起风了 / 买辣椒也用券 / 325s：5 条 5221ms → top1 **LRCLIB 起风了 326 total=1.00**；Acoustic（321s）、错歌名 最后一卷胶片/第三人称 后排；auto LRCLIB 1.00；
  - 摄影艺术 / 许嵩 / 241s（探针目标时长按 demo 近似）：8 条 5215ms → top1 酷狗 摄影艺术 许嵩 endTime 252.24（无平台时长，duration 分 0.61）total=0.91；网易云 267s 版本、36s 铃声版本后排；auto 酷狗 0.91；
  - 七里香 / 周杰伦 / 299s：3 条 5221ms → top1 LRCLIB 七里香 299 total=1.00；孙燕姿 遇见 后排；auto LRCLIB 1.00。
  - 说明：探针里 auto 紧跟 search 之后命中候选缓存（4~8ms）；冷启动 auto 仍需一次四来源网络搜索（本次 search ~5.2s，瓶颈在网易云搜索接口，四来源并发 + 来源内并发已是当前结构下最快；旧实现来源内串行更慢）。探针目标时长多为人工近似（如摄影艺术 demo 241s），实际以真机歌曲 duration 为准。
- 需真机复测：
  1. 打开「换歌词」：结果应按歌名/歌手/版本/时长综合排序；卡片显示「时长」；同歌重开搜索走缓存更快；
  2. 自动匹配：旧 auto 歌曲第一次播放会在后台重排（先显示旧词，成功后替换）；日志 `[lyric] auto ok ... score=...`；手动选过的歌词不应被覆盖；
  3. 扫光：播放页/歌词页换行应比 2.3.4 更贴音频（最多 ~60ms）；首页底栏换行不再等 1 秒；最后一句按 4 秒扫完；暂停/拖进度/±偏移/切歌后仍对齐；
  4. 回归 2.3.4：页面过渡、滑动暂缓 progress、图标、设置返回等；LX 17 源/B 不受影响。
- 未做：A 整理文件夹、上传/查重；PC 评论/流式/倍速/可视化等；同步 schema 未动；不发布。

## 4. 文件

- `Sources/Logic/LyricMatchLogic.swift`（新）：歌名/歌手/版本/真实时长打分、去重 key。
- `Sources/LyricProviders.swift`：来源真实时长、来源内并发、3 分钟缓存、综合排序、`fetchBest` 弱匹配回退、`LyricBestMatch`。
- `Sources/AppModel+Lyrics.swift`：`best.result/score`、旧 auto 缓存后台重排（`lyricMatcher.v2` 标记 + 10 分钟失败退避）、日志。
- `Sources/Logic/LyricsLogic.swift`：最后一句 span 固定 4s。
- `Sources/AppModel+Player.swift`：periodic 0.25→0.06s、换行当拍强制 progress/`currentLine`/锁屏更新、保存计数 17 ticks。
- `Sources/UI/SmoothKaraokeText.swift`：新增 `SmoothKaraokeLine`（底栏每帧换行 + 扫光）。
- `Sources/UI/MainScreen.swift`：`barLyric` 改用 `SmoothKaraokeLine`。
- `Sources/UI/LyricSearchView.swift`：综合排序文案、真实时长展示、预览 0.25s。
- `Tests/LogicTests.swift`：5 个新评分测试 + 扫光最后一句断言。
- `Tools/lyric-probe/main.swift` + `.github/workflows/build.yml`：仅 dispatch 的歌词探针；不影响正式构建。
- `docs/LYRIC-PROBE-2.3.5.json`、`docs/LYRIC-PROBE-2.3.5.log`（探针输出）。
