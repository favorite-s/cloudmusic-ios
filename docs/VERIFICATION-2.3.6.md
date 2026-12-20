# 验证记录 · 云盘音乐 iOS 2.3.6（搜索输入卡顿 / 上传时间戳与纯数字 _N 后缀整理 / 与 Android 同步口径）

- 日期：2026-12-20
- 仓库：https://github.com/favorite-s/cloudmusic-ios；测试分支 `lx-sources`（**未 tag、未 push main、未发布**；2.3.6 未发布）
- 版本：**2.3.6 (51)**；不改同步 schema
- 前序：2.3.5 歌词搜索/自动匹配/扫光；2.3.4 页面过渡；2.3.3 设置返回；2.3.2 原生分页；2.3.0 LX + B。

## 0. 用户反馈

1. **唤出输入法搜索输入会很卡**。
2. 附图：`盗将行` / `盗将行_20190730_220150` / `盗将行_20190814_011654`（花粥 马雨阳，均 19.8MB，同名合并已开）**没有合并**；问 Android 怎么做。
3. 再附图：`dd` 的 `211988085_2`、`230435527_2` … 等 9 首（纯数字歌名 + `_2`）；要求 **安卓也归「自动整理曲库」开关整理**；这类纯数字歌名也要整理，但 **像 9277 这种正常歌曲不要误杀**。
4. 澄清：“不是 9277 这种不整理，是整理像之前那样就行，只是说这种要排除一下是正常歌曲，不要误杀。” → 9277 **不特判豁免**，现有整理/合并照旧；新规则只是不能误伤正常歌名。

## 1. 搜索输入卡顿

### 根因
- 旧 `LibraryPage` 自己持有 `@FocusState searchFocused`；焦点变化（唤出键盘）让整个 LibraryPage + 双页 TabView（两页 1141 首 ForEach）重算。
- `TextField` 直接绑定 `model.searchText`（@Published）；**每输入一个字符** → `didSet` → `rebuildDisplay()`：
  - `activeSongs` 过滤 1141 首；`favorites.contains(where:)` 33×1141 收藏匹配；`LibraryOrganizer.buildPlan`（排序/同名合并/分组）；收藏排序；两个 tab 的搜索过滤；全部在主线程 → 输入/候选字更新明显卡。
- Android 9.19.10 的 `searchBox.afterTextChanged` 也是每次 `applyFilter()` 重建 `buildGroupPlan`，**尚无防抖**（Android 同学确认）。

### 2.3.6 修复
- **`LibrarySearchBar` 独立子视图**（`MainScreen.swift`）：
  - 自己持有 `@State draft` + 自己的 `@FocusState focused`；敲字/唤出键盘/候选字更新只重算这个 42pt 小视图，**不触发 LibraryPage / TabView 整页重算**；
  - **160ms 防抖**：输入停顿 160ms 才把词写入 `model.searchText`；连续输入只会在停顿后过滤一次；
  - 清空按钮立即生效；回车立即生效并收起键盘；外部清空/切页（onChange of model.searchText）同步回 draft；onDisappear 取消未执行 task；
  - 播放行时 `dismissKeyboard()` 收键盘（替代旧 `searchFocused=false`）。
- **搜索只过滤，不再重建 plan**：
  - `rebuildDisplay()` 现在把未过滤的 base 存好：`libraryLocalBase` / `libraryFavoriteBase` / subtitles、`displayBaseSongs`（其它页）；
  - `searchText.didSet` 只调 `applySearchFilter()`：过滤预建 base（云盘/我喜欢的两个列表都过滤；其它页过滤 displayBaseSongs），**不再 activeSongs / 收藏匹配 / buildPlan / 排序合并**；清空搜索直接还原 base；
  - 归档 B 合并、收藏/删除、排序设置变化等仍走 `rebuildDisplay()` 更新 base；搜索中结果正确。
- 2.3.4/2.3.5 的原生双页分页、进度节流、页面过渡等保留。

## 2. 歌曲合并：上传时间戳 & 纯数字 `_N`

### 2.1 排查结论（含 Android）
- 用户 2.3.5 真机曲库共 1141 个原始文件，合并后显示 670 首。
- 6 个带上传时间戳的文件（3 组）：
  - 盗将行_20190730_220150 / _20190814_011654（花粥 马雨阳，19.8MB；同组还有 盗将行 / (1)/(2)/(3)）
  - 某某_20190730_220204 / _20190814_011708（孟凡明；同组还有 某某 / (1)(2)?）
  - 你是年少的欢喜_20190814_011704 / _20190730_220159（孟大C）
- 9 个 `dd` 的纯数字 `_2` 文件：`230435527_2`, `306688724_2`, `299603511_2`, `270097629_2`, `297455656_2`, `295787673_2`, `299515847_2`, `284088863_2`, `211988085_2`（artist dd；raw `dd-<digits>_2.mp3`）。
- 9277 家族：`北岛诗-9277.mp3` / `(1)` / `(2)`（均 2.9MB，**现有 clean/同名合并已归 1 行**）；`深七-9277.mp3`、`9277.mp3`、`深七 - 9277.mp3`（5.7MB）；`深七-9277☆免费资源微信kisslixu_3.mp3`。本命 9277 不受新规则影响；现有整理仍照旧。
- **Android 9.19.10（1031）确认同样没处理**：`SongName.versionBase` 只剥括号版本与 Live/伴奏 等；`clean` 只去 `[mqms]`/`(n)`；`songTitleKey = norm(versionBase(title))`。所以 Android 对 盗将行 三首也会分成三行；`_2` 数字后缀同样无规则。
- 现有合并规则（两端一致）：`mergeSameName` 开 → 按 titleKey 同名合并（**忽略歌手与大小**），代表优先收藏（多个取最大/ID），否则最大；`mergeSameName` 关 + `autoOrganize` 开 → 同名且体积差 <0.5MB 同簇（`SAME_SIZE_TOLERANCE=512KB`）。19.8MB 的盗将行属于同簇。

### 2.2 2.3.6 iOS 规则（`SongName`，纯逻辑 + 单测）
- **上传时间戳** `stripUploadTimestamp`：
  - 只剥**末尾**：`_YYYYMMDD_HHMMSS` 或 `_YYYYMMDD`；**前缀必须是 `_` 或空白**，年份 19xx/20xx，日期/时分秒数值合法（hour 00–23）；
  - 放进 `versionBase` 的循环（与括号版本词一起迭代，兼容 `...(Live)_20190909_220150` 与 `..._20190909_220150 (Live)`）；
  - 在 `SongName.of`（organize=true 的解析字段 title）、`displayTitle` 里也剥 → 显示标题变 `盗将行`，不再带时间戳。
  - 不匹配普通年份/日期：`1984`、`2002年的第一场雪`、`Track_2019`、`Song_20241399` 不动。
- **纯数字歌名 `_N` 后缀** `stripNumericIdSuffix`：
  - 仅匹配 `^(\d+)_(\d{1,3})$` → `$1`：`230435527_2`→`230435527`、`211988085_2`→`211988085`；
  - 同样进 `of` / `displayTitle` / `versionBase`（organize=true 才生效）；
  - **只动 transform 后的 title（显示/分组 key）；raw file name / id / 云盘文件不改**；
  - `9277`（无后缀）不动；`9277☆免费资源微信kisslixu_3`（基数非纯数字）不动；`Track_2`、`123abc_2` 不动；**没有 9277 特判/保护名单**。像之前一样，`9277(1)/(2)` 仍由原 `clean` 去 `(n)`、同名合并为一首。
- **归「自动整理曲库」**：`organize=true` 才做上述 title 清理/合并；`organize=false` 显示原始文件名（`盗将行_20190730_220150`、`230435527_2`），与之前一致。
- 合并后预计：1141 raw，合并显示 670 → **664 首（-6：3 组时间戳各少 2 行）**；9 首数字歌名只改显示（例如 `230435527_2`→`230435527`），不会再合并（彼此不同数字、无 base 对应），但数字 `_N` 后缀去掉；9277 家族保持原有整理效果。
- Android 已收到同一口径（含澄清：不特判 9277）并要求同步；Android 尚未改，等他们排期。

## 3. 验证（2.3.6）

- 构建：最初 #50623971261 编译成功但单测抓到 时间戳正则 hour 只允许 00–19（22:01:50 不匹配）→ 修 `[01]\d|2[0-3]`；后 **#50624285971** success（44/44，commit f39a771）；加 `_N` 数字后缀后 **#50624589802** success（44/44，commit `0c7ecb2`）；最后补 9277 澄清断言（同一测试方法内，**仍 44 个测试**）后 **#50624906563**（commit `15255c1`）**success，44/44**；
  - 最终交付 IPA **2,419,848 字节** SHA-256 `efb9e36fa7700659d281e6dc186702627fbe833e969f31830ba4caf7d69e89a5`；zip 2,407,679 字节 SHA-256 `058d5f83e90bb65e07777edbaa1b2dc75631f41da454aa457aa83cb6551cbf44`（测试包，不发布）。
  - （#50624589802 的 IPA 为同字节数、SHA 32b14af0…；以最终 #50624906563 的 efb9e36f… 为准。）
- 测试：44 tests（新增 `testUploadTimestampSuffixStripsAndMerges` 1 个；其中含 9277 澄清断言）；`TEST SUCCEEDED`。
- 快照：#50624595640（commit `0c7ecb2`）→ 待填。
- **Android 已同步并真机验证**（9.19.11 / 1032，4,822,310 B，SHA-256 `07E98B3F0D0D98A10A65567C5B7FE0939D533EFDBCAFCCE86C30074B4CE86377`，未发布）：
  - 无 9277 特判；`^(\d+)_(\d{1,3})$` 同 iOS；时间戳 `UPLOAD_TIMESTAMP_SUFFIX` 同口径；进 versionBase 循环与 `SongName.of(song,true)` 显示 title，归自动整理；单测 4/4。
  - 真机（Android 本机 1133 首）：pinyin 搜 daojiangxing → 仅 1 条「盗将行」；搜 dd → `297455656`（来自 dd-297455656_2.mp3）；搜 9277 → 9277（深七）正常；显示「曲库 668 首」。
  - Android 搜索防抖本次未跟（仍即时 applyFilter）；不阻塞 iOS 2.3.6。
- 需真机复测：
  1. 唤出输入法 → 点搜索框 → 连续输入：应明显顺滑，候选字/退格不卡；160ms 后列表才过滤；清空/回车即时。
  2. 列表搜索：应显示「盗将行」合并为一行（四首变一首），总曲库数 670→约 664；`某某`、`你是年少的欢喜` 的时间戳版本也应合并。
  3. `dd` 的 9 首应显示 `230435527`…（无 `_2`）；`9277`、`9277☆免费资源微信kisslixu_3` 不变；`9277(1)/(2)` 仍旧合并。
  4. 关闭「自动整理曲库」→ 恢复原始标题/文件名；再开回来合并恢复。收藏某时间戳版本后代表应优先该收藏版本（原规则）。
- 未做：A 整理文件夹、上传/查重；PC 评论/流式/倍速/可视化等；同步 schema 未动；不发布。

## 4. 文件

- `Sources/UI/MainScreen.swift`：新增 `LibrarySearchBar`（局部 draft/focus + 160ms 防抖 + 清空/回车即时/外部同步）；移除 LibraryPage @FocusState；`play` 用 `dismissKeyboard()`。
- `Sources/AppModel.swift`：`searchText.didSet → applySearchFilter`；base 缓存（libraryLocalBase/libraryFavoriteBase/displayBaseSongs）；`applySearchFilter()` 只过滤；rebuildDisplay 写 base。
- `Sources/Logic/NameLogic.swift`：`stripUploadTimestamp`、`stripNumericIdSuffix`；接入 `of` / `displayTitle` / `versionBase`。
- `Tests/LogicTests.swift`：`testUploadTimestampSuffixStripsAndMerges`（时间戳、数字后缀、9277 正常歌名不误杀、原合并/clean 照旧）。
- Android 同步：已把规则/示例/9277 澄清发给 Android 会话；Android 9.19.10 现状不支持该类后缀，待其更新。
