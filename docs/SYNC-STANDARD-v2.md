# 云盘音乐 · 同步标准 v2（2026-12-19）

适用：Android 9.13.0+ 与电脑版同日实现（`electron/favoritesSync.js` + `store.js` + tests）。
共享文件仍只有一份：天翼云盘根目录 `folderId=-11` 的 `云盘音乐收藏名单-<时间>.json`
（旧前缀 `云音乐收藏名单-*` 自动迁移）。手机/电脑都按 `lastOpTime` 最新取用。

## 0. 为什么从 v1 升到 v2

- v1：`dirty` 且已有云端名单时，**不下载远端，直接上传本地收藏并删旧文件**。
  `dirty` 是收藏/歌词/偏移/删除共用 —— 手机只改了歌词偏移也会把电脑刚加的收藏覆盖掉。
- v1：取消收藏没有墓碑，只靠“整表上传少一条”表达；无法与其他设备的新增安全合并。
- v2：**永远先下载最新远端并逐项合并，合并结果有差异才上传**；取消收藏用
  `favoriteRemoved` 墓碑，与 `favorites[].addedAt` 比较“时间较新者胜，相同时间删除优先”。

## 1. 共享 JSON

旧字段不变（`format` 仍为 1）：

```json
{
  "app": "云盘音乐", "format": 1, "updatedAt": 1797688000000,
  "favorites": [{"id": "…", "name": "…", "size": 123, "addedAt": 1797680000000}],
  "lyrics": [{"id": "…", "text": "[00:00.000] …", "updatedAt": 1797680000000}],
  "lyricOffsets": [{"id": "…", "offset": 500, "updatedAt": 1797680000000}],
  "deleted": [{"id": "…", "name": "…", "size": 123, "deletedAt": 1797680000000}],
  "favoriteRemoved": [{"id": "…", "name": "…", "size": 123, "removedAt": 1797680000000}]
}
```

- **`favoriteRemoved`（v2 新增）**：取消收藏墓碑数组；`removedAt > 0`（毫秒）。
  有 id 用 id，无 id 用 name（key 规则与 favorites 相同）。
- **`favorites[].addedAt`**：收藏时间（毫秒）。**旧数据缺 addedAt 一律当作 0**。
  legacy 迁移/回写时**不要凭空造新时间**（缺就写 0）；用户新收藏时 addedAt=now。
- **key 规则**：有 id → `id`（等价 `i:<id>`）；无 id → `name`（等价 `n:<name>`）。
  比较 favorites 与 favoriteRemoved 用同一个 key。
- **事件胜出规则**：
  - 同一 key 的收藏事件时间 = `addedAt`（缺 0）；取消事件时间 = `removedAt`。
  - 较新者胜；**时间相同（`removedAt >= addedAt`）删除优先**。
  - 同一 key 多条取消取最大 `removedAt`；多条收藏取最大 `addedAt`。
- **lyrics / lyricOffsets**：沿用 v1 —— 按 id 逐条 `updatedAt` 较新者胜；相同 `updatedAt`
  但内容/偏移不同 → 视为本地较新，需要上传。缺 `updatedAt` = 0。
- **deleted**：沿用 v1 —— `deletedAt` / `restoredAt` 取较新的事件，时间相同删除优先；
  同一 key 只保留最新事件。
- 旧客户端会忽略 `favoriteRemoved`（安全，不破坏旧字段）；v2 客户端缺 `favoriteRemoved`
  的旧文件按空数组处理。

## 2. 同步算法（两端必须一致）

输入：远端最新文件解析出的 `remote`（favorites / favoriteRemoved / lyrics / lyricOffsets /
deleted）与本地状态；本机 `dirty`、`changedAt`、`syncedOnce`；`generation`（退出登录/换号递增）。

1. **列表/下载**：列出所有 `云盘音乐收藏名单-*.json`，取 `lastOpTime` 最新 `latest`；
   有则下载并解析（favorites 解析失败 → 本轮失败，不动本机）。旧前缀 `legacy` 需要迁移。
2. **收藏合并**：
   - `adds[key]` = 远端 ∪ 本地 中 `addedAt` 最大的收藏（缺 addedAt=0）；
   - `rems[key]` = 远端 ∪ 本地 中 `removedAt` 最大的取消墓碑；
   - 对 key 并集：`rems` 存在且（无 `adds` 或 `rems.removedAt >= adds.addedAt`）→ 取取消；
     否则取收藏。输出 `merged.favorites` 与 `merged.favoriteRemoved`。
3. **歌词/偏移合并**：远端 `updatedAt` 更新 → 写回本地；本地更新/独有 → 保留本地。
   `needsUpload` 沿用 v1：有本地较新/独有/远端没有的歌词或偏移 → true。
4. **删除事件合并**：远端事件较新 → 应用本机（`deleted.txt`/`deleted_restored.txt`/library）；
   本地较新/远端没有 → needsUpload=true。
5. **是否上传**：
   - 无 latest：本地有收藏、取消墓碑、歌词/偏移、删除事件任一 → 上传；全空 → 不同步（成功）。
   - 有 latest：`latest.legacy`，或 `merged.favorites` 与 remote 不等
     （key→id|name|size|addedAt），或 `merged.favoriteRemoved` 与 remote 不等
     （key→removedAt），或 lyrics/offsets 需补传，或 deleted 需补传，或本机 dirty → 上传。
   - 比较的是合并后的内容，不是“dirty 与否”。
6. **落本机**（上传前）：收藏 `replaceFavorites(merged.favorites)`、取消墓碑写回
   `favoriteRemoved`、应用远端较新的歌词/偏移/删除事件。**先把 dirty 置 true**（若将上传），
   上传失败时保留 dirty；上传成功后 `dirty = (changedAt != 本轮快照)`。
7. **上传**：写新的时间戳名单（含 `favoriteRemoved`）→ 校验云盘确实存在该新文件 →
   成功后才删旧文件（**不删新文件**）；失败：不动旧文件、保留 dirty、返回失败并等待重试。
8. **不上传**：只删除比 `latest.id` 旧的其他名单文件（保留最新）；`syncedOnce=true`，
   `lastFile=latest.name`，dirty 按 changedAt 处理。
9. **代次/并发**：退出登录/换号使旧同步失效（generation）；下载完应用本地前若 `changedAt`
   变了 → 本轮返回“重试”，不应用旧合并结果。上传前同样做代次检查。
10. 退出登录：清本机 favorites、`favoriteRemoved`、歌词/偏移、删除墓碑与 sync 状态；
    云盘名单保留。
11. 所有旧/新客户端都不要改 `format` 的语义（仍为 1）。新字段可忽略。双方尽快升级。

## 3. 本地写入点（两端对应）

- 收藏：`favorites` 加一项 `{id?,name,size,addedAt=now}`；**清掉同 key 的 favoriteRemoved 墓碑**。
- 取消收藏：写/更新 `favoriteRemoved {id?,name,size,removedAt=now}`；从本机收藏移除。
- 应用合并结果的 replaceFavorites：同时落 `favoriteRemoved`（不要改其时间）。
- 退出登录 / 换号：清 favorites + favoriteRemoved + deleted + sync 状态；**歌词/封面/自定义歌词按账号目录保留**（9.14.0 起 accounts/<key>/{meta,cover}、chosen_lyric_<key>，退出只切当前账号指针、不删缓存）。
- 同步成功后保留 `favoriteRemoved`（不主动清理；数量很小）。

## 4. 双端对拍用例（必须一致）

1. 手机取消收藏 X（removedAt=1000），电脑 favorites 有 X(addedAt=500) → 合并无 X，
   favoriteRemoved 含 X(1000)。
2. 电脑新加 Y(addedAt=2000)，手机 dirty 仅因歌词偏移 → 合并保留 Y 并上传（不丢 Y）。
3. 电脑重新收藏 X(addedAt=3000) vs 手机 removedAt=1000 → favorite X(3000) 赢，无 X 墓碑。
4. `removedAt == addedAt` → 删除赢。
5. 旧 favorites 缺 addedAt(0) 与 remote 取消墓碑 removedAt>0 → 取消赢；回写不添 addedAt。
6. 只有歌词/偏移（无收藏）→ 仍要上传建立名单。
7. 无本地改动且合并结果等于 remote → 不上传，只删比 latest 旧的文件。
8. 上传失败 → 旧文件仍在、dirty 仍 true、下次自动重试。
9. 两端同时：手机取消 X、电脑新增 Y → 合并后 X 取消、Y 保留。
10. dirty 仅因删除记录/歌词 → 远端新增收藏不丢。

## 5. 兼容与风险

- v2 不修改 `format` 数值与旧字段含义；旧客户端忽略 `favoriteRemoved`。
- 旧客户端在 dirty 时仍可能整表覆盖 v2 文件；两端都要升级后才完全生效。
- 事件时间来自设备时钟；明显的时钟偏差会按时间较新者胜（与 v1 相同的假设）。
- 本文件与 `D:\yds\cloudmusic-pc\SHARED-SYNC-9.9.6.md`、`D:\yds\cloudmusic-grok\SYNC-SHARED-9.9.6.md`
  的 v2 章节保持一致。

## 6. 账号归属（跟着登录账号走，不是跟着设备走）

- 共享名单位于**登录账号自己的**云盘根目录 folderId=-11；账号不同读取的是各自的云盘目录，账号 A 的名单不会给 B。
- favoriteRemoved、favorites、lyrics、lyricOffsets、deleted 都在共享 JSON 里跨设备传递；files/favorite_removed.json、favorites.json 只是本机缓存。
- 新设备 / 同账号另一台设备（手机⇄电脑）首次同步：local 为空时以远端 favorites + favoriteRemoved 合并胜出结果为准，并落本地缓存；没有差异不上传。旧设备缺 favoriteRemoved 按空数组。
- 取消收藏墓碑也会随 JSON 到另一台设备：另一台设备合并时看到墓碑 → 取消该收藏（较新者胜）。
- 退出登录 / 换账号：清本地 favorites、favoriteRemoved、deleted 与同步状态（syncedOnce/lastFile/dirty/generation）；**歌词/偏移/封面/自定义歌词缓存按账号目录保留（accounts/<key>/{meta,cover}、chosen_lyric_<key>），只切当前账号指针、不删；切回同账号免重下**；云盘名单保留给同账号下次登录；换号后旧线程回调一律作废。
- 电脑端与手机端共用同一份名单与同一套 v2 规则；两端均升级后该行为一致。

## 7. 落地记录（2026-12-19 21:35）

- Android：9.13.0 v2 真机（取消→31+墓碑、重收藏→32+清墓碑、新设备同账号 local=0 remote=31 favRemovedRemote=1 → 31 首+墓碑）；9.14.0 账号目录 `files/accounts/<encryptAccount>/{meta,cover}` + `chosen_lyric_<key>`（旧 30/1137/9 迁移、假 key 隔离 freshLyric=false、恢复真 key freshLyric=true、退出切指针不删缓存）。
- PC：21:14 账号分目录 `data/accounts/<sha256(encryptAccount) 前16>/{cover,meta,chosen_lyrics.json}`（owner 6e79c899…；旧 cover 765/meta 176/chosen 迁移；退出/换号 setAccountOwner('') 切 guest 不删旧；同账号换 sessionKey 回原目录）；21:33 按 `PC-CODE-REVIEW-20261219.md` 修 P1 5/5、P2 12、P3 若干；`npm run test:unit` **64/64**（favorites-sync 36/36、account-cache 6/6、review-fixes 5/5）；asar 737D9CF1… / Setup 1CE714B1… / Portable 73D88470…；21:33 真云 local=32 remote=32 upload=false。未修 P3：nameFixer 网络失败 namecheck、媒体服务鉴权/CORS、直链刷新冷却、已下载页代表版本。
- 两端对拍：§4-1…4-10 全部一致（PC 单测 + Android 真机）；本文件与两份 SHARED-SYNC 文档同步。

## 8. 账号级歌词/封面缓存目录（9.14.0，与同步数据区分）

- 目的：换账号互不干扰、切回原账号不用重新下载；**缓存不是同步数据**，不写共享 JSON。
- 目录（Android）：`files/accounts/<accountKey>/meta`（.lrc/.chosen/.off）、`.../cover`（.img/.miss）；自定义歌词 prefs 名 `chosen_lyric_<accountKey>`。
- accountKey 只取云盘 `getUserBriefInfo.action` 的 `encryptAccount`（稳定账号标识，与设备无关）；**不要用 sessionKey/userAccount**（sessionKey 每次登录变）。PC 可用 sha256(encryptAccount) 前16位或直接用 encryptAccount。
- 首次：得 key 时把旧全局 meta/cover/chosen_lyric 迁移到当前 key 目录，随后删除旧全局（不是复制，避免残留）。
- 退出/换号：只清当前账号指针，**不删** accounts/<旧 key> 下的歌词/封面/chosen；收藏/favoriteRemoved/deleted/sync 仍按 v2 清空（它们走云文件同步，不靠本地缓存）。
- 新设备/同账号再登录：key 相同 → 直接复用原目录；不需要重新下载。另一账号 key 不同 → 空目录，互不可见。
- 歌词偏移 `.off` 在账号 meta 内，随账号保留；PC 若 offset 是全局临时设置则按 PC 规则。
- 删除/清理：设置里“清空歌词缓存/封面缓存”只清当前账号目录；`CacheClean.purgeNonEssential` 必须保留 `accounts` 与 `favorite_removed.json`（9.14.0 前曾会被启动清理删掉）。

## 9. PC 端 v2 范围（明确排除 lyrics/offset 双向合并）

- PC 端 v2 消费 favorites、favoriteRemoved、deleted 的双向合并。
- **lyrics / lyricOffsets：PC 端只原样保留（解析/上传透传，不丢手机数据），不应用、不上传 PC 自有歌词/偏移**。PC 自己的歌词选择/全局 lyricOffsetMs 是本地设置，不进共享 JSON；手机端（Android）是歌词/偏移双向合并的唯一实现端。
- PC 的 library / recent / downloads / audio 缓存是设备本地，不按账号切或搬；PC 账号目录只覆盖 cover / meta / chosen_lyrics。
- PC ownerKey = sha256(encryptAccount) 前 16 位（保留旧 6e79c899… 兼容）；手机 = encryptAccount 小写。两者都只用稳定账号标识，不含 sessionKey。