import Foundation

extension AppModel {

    // MARK: - Paths

    func metaFile(for songId: String) -> URL {
        AppPaths.metaDir(accountKey).appendingPathComponent(AppPaths.safeFileStem(songId) + ".lrc")
    }

    func readCachedLyric(_ songId: String) -> String? {
        let f = metaFile(for: songId)
        guard AppPaths.fileSize(f) > 0, let text = try? String(contentsOf: f, encoding: .utf8) else { return nil }
        return text
    }

    func writeCachedLyric(_ text: String, songId: String) {
        let f = metaFile(for: songId)
        try? AppPaths.fm.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.data(using: .utf8)?.write(to: f, options: .atomic)
    }

    private func autoLyricIsFresh(_ songId: String) -> Bool {
        let f = metaFile(for: songId)
        guard let attrs = try? AppPaths.fm.attributesOfItem(atPath: f.path),
              let date = attrs[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(date) < 30 * 24 * 3600
    }

    // MARK: - 自动歌词匹配升级（2.3.5：四源综合打分）

    /// 旧的自动歌词缓存是按“只比结尾时间”选的；新版本第一次播到旧缓存时后台重排一次，
    /// 页面先显示旧词不空白；成功后覆盖 auto 缓存并标记。手动 selected/chosen 永不覆盖。
    private static let lyricMatcherVersion = 2

    private func matcherVersionKey(_ songId: String) -> String { "lyricMatcher.v\(Self.lyricMatcherVersion).\(songId)" }
    private func matcherAttemptKey(_ songId: String) -> String { "lyricMatcher.attempt.\(songId)" }

    private func needsLyricMatcherUpgrade(_ songId: String) -> Bool {
        let d = UserDefaults.standard
        if d.integer(forKey: matcherVersionKey(songId)) >= Self.lyricMatcherVersion { return false }
        let last = d.double(forKey: matcherAttemptKey(songId))
        // 失败后 10 分钟内不反复联网重试；下次打开/切歌再试。
        return last <= 0 || Date().timeIntervalSince1970 - last > 600
    }

    private func markLyricMatcherAttempt(_ songId: String) {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: matcherAttemptKey(songId))
    }

    private func markLyricMatcherUpgraded(_ songId: String) {
        let d = UserDefaults.standard
        d.set(Self.lyricMatcherVersion, forKey: matcherVersionKey(songId))
        d.removeObject(forKey: matcherAttemptKey(songId))
    }

    // MARK: - Device-local lyrics layer (downloaded / imported local music)

    /// 设备级歌词的自动歌词缓存 30 天新鲜度（与账号 meta 缓存一致）。
    private func deviceAutoIsFresh(_ rec: LyricRecord) -> Bool {
        guard rec.updatedAt > 0 else { return false }
        return nowMillis() - rec.updatedAt < Int64(30 * 24 * 3600) * 1000
    }

    /// 当前歌曲的偏移：已下载 / 本机导入读设备层（没有设备 offset 时才回退账号 offset 作为迁移）。
    func offset(for song: Song) -> Int {
        if isDeviceOwnedSong(song) {
            if let off = deviceLyrics.offsets[song.id] { return off.offset }
            return lyricOffsets[song.id]?.offset ?? 0
        }
        return lyricOffsets[song.id]?.offset ?? 0
    }

    /// 设备层（已下载 / 本机导入）的歌词/偏移是 canonical：
    /// 登录时**仅当当前账号云盘曲库仍包含这个 song id** 才镜像账号层并参与共享同步
    /// （三端统一：Android 用 inCloudLibrary(sid)；PC 同口径；不按“收藏里有”镜像）。
    /// 本机导入的 `local:` 没有云盘 id → 永不镜像 / 不同步。每个 id 的歌词 / 偏移只属于这首歌。
    func shouldMirrorDeviceLyric(_ song: Song) -> Bool {
        guard authState == .loggedIn else { return false }
        guard !isLocalImportedSong(song) else { return false }
        return songs.contains(where: { $0.id == song.id })
    }

    /// 首次把已下载歌曲纳入设备层时，把账号里已有的 chosen / 自动缓存 / offset 拷一份过来（只补空，不覆盖设备层）。
    func migrateAccountLyricsToDeviceIfNeeded(_ song: Song) {
        guard accountKey.isEmpty == false, isDeviceOwnedSong(song) else { return }
        var changed = false
        if deviceLyrics.chosen[song.id] == nil {
            if let c = chosenLyrics[song.id], LyricsLogic.usable(c.text) {
                deviceLyrics.chosen[song.id] = LyricRecord(id: song.id, text: c.text, updatedAt: c.updatedAt)
                changed = true
            } else if let cached = readCachedLyric(song.id), LyricsLogic.usable(cached) {
                deviceLyrics.auto[song.id] = LyricRecord(id: song.id, text: cached, updatedAt: nowMillis())
                changed = true
            }
        }
        if deviceLyrics.auto[song.id] == nil, deviceLyrics.chosen[song.id] == nil,
           let cached = readCachedLyric(song.id), LyricsLogic.usable(cached) {
            deviceLyrics.auto[song.id] = LyricRecord(id: song.id, text: cached, updatedAt: nowMillis())
            changed = true
        }
        if deviceLyrics.offsets[song.id] == nil, let off = lyricOffsets[song.id] {
            deviceLyrics.offsets[song.id] = OffsetRecord(id: song.id, offset: off.offset, updatedAt: off.updatedAt)
            changed = true
        }
        if changed {
            saveDeviceLyrics()
            if let text = deviceLyrics.chosen[song.id]?.text ?? deviceLyrics.auto[song.id]?.text {
                writeLyricSidecar(for: song, text: text)
            }
        }
    }

    /// 登录 / 激活账号后：把当前账号已有的歌词/缓存/偏移补进已下载歌曲的设备层（只补空，不覆盖）。
    func migrateAllDownloadedLyricsToDeviceIfNeeded() {
        guard !accountKey.isEmpty else { return }
        for rec in downloads where rec.state == .done {
            migrateAccountLyricsToDeviceIfNeeded(downloadedSong(for: rec))
        }
    }

    /// 自动抓到的歌词：设备歌曲写设备层 + 旁路 .lrc；云盘歌曲仍写账号 meta 缓存。
    private func storeAutoLyric(_ text: String, for song: Song) {
        if isDeviceOwnedSong(song) {
            deviceLyrics.auto[song.id] = LyricRecord(id: song.id, text: text, updatedAt: nowMillis())
            saveDeviceLyrics()
            writeLyricSidecar(for: song, text: text)
        } else {
            writeCachedLyric(text, songId: song.id)
        }
    }

    /// 下载完成后调用：把已有的账号歌词/偏移迁到设备层；没有可用歌词就后台抓一份，
    /// 写设备层 + 音频旁 .lrc（之后换号 / 退出仍可看歌词，不跟账号走）。
    func prepareDeviceLyricsAfterDownload(song: Song) {
        migrateAccountLyricsToDeviceIfNeeded(song)
        if deviceLyrics.chosen[song.id] != nil || deviceLyrics.auto[song.id] != nil { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let title = self.displayTitle(song)
            let artist = self.displayArtist(song)
            guard let best = await LyricProviders.fetchBest(title: title, artist: artist, duration: 0) else {
                DiagLog.log("lyric", "download auto miss \(song.name)")
                return
            }
            guard self.isDeviceOwnedSong(song) else { return }
            if self.deviceLyrics.chosen[song.id] == nil && self.deviceLyrics.auto[song.id] == nil {
                let text = best.result.lyric
                self.deviceLyrics.auto[song.id] = LyricRecord(id: song.id, text: text, updatedAt: nowMillis())
                self.saveDeviceLyrics()
                self.writeLyricSidecar(for: song, text: text)
                self.markLyricMatcherUpgraded(song.id)
                if self.currentSong?.id == song.id, self.lyrics.isEmpty {
                    self.lyrics = LyricsLogic.parse(text)
                    self.currentLine = -1
                    self.updateCurrentLine(force: true)
                }
                DiagLog.log("lyric", "download auto ok \(song.name) source=\(best.result.source) score=\(String(format: "%.2f", best.score.total))")
            }
        }
    }

    // MARK: - Loading / displaying lyrics

    /// 切歌或同步更新后调用：先秒出已选/已缓存歌词，再决定是否联网抓自动歌词。
    /// 已下载 / 本机导入的歌曲优先读设备级歌词层（不跟账号走）。
    func loadLyrics(for song: Song) {
        lyricLoadGeneration &+= 1
        let gen = lyricLoadGeneration
        lyricsMessage = ""

        if isDeviceOwnedSong(song) {
            migrateAccountLyricsToDeviceIfNeeded(song)
            lyricOffsetMs = offset(for: song)
            if let chosen = deviceLyrics.chosen[song.id], LyricsLogic.usable(chosen.text) {
                lyrics = LyricsLogic.parse(chosen.text)
                currentLine = -1
                lyricsLoading = false
                updateCurrentLine(force: true)
                DiagLog.log("lyric", "device chosen hit \(song.name) lines=\(lyrics.count)")
                return
            }
            if let auto = deviceLyrics.auto[song.id], LyricsLogic.usable(auto.text) {
                lyrics = LyricsLogic.parse(auto.text)
                currentLine = -1
                lyricsLoading = false
                updateCurrentLine(force: true)
                DiagLog.log("lyric", "device auto hit \(song.name) lines=\(lyrics.count) fresh=\(deviceAutoIsFresh(auto))")
                if deviceAutoIsFresh(auto) {
                    if needsLyricMatcherUpgrade(song.id) {
                        markLyricMatcherAttempt(song.id)
                        lyricsLoading = true
                        lyricsMessage = ""
                        fetchAutoLyric(song: song, gen: gen)
                    }
                    return
                }
                lyricsLoading = true
                lyricsMessage = ""
                fetchAutoLyric(song: song, gen: gen)
                return
            }
            lyrics = []
            currentLine = -1
            lyricsLoading = true
            lyricsMessage = "歌词加载中…"
            fetchAutoLyric(song: song, gen: gen)
            return
        }

        lyricOffsetMs = lyricOffsets[song.id]?.offset ?? 0

        if let chosen = chosenLyrics[song.id], LyricsLogic.usable(chosen.text) {
            lyrics = LyricsLogic.parse(chosen.text)
            currentLine = -1
            lyricsLoading = false
            updateCurrentLine(force: true)
            DiagLog.log("lyric", "chosen hit \(song.name) lines=\(lyrics.count)")
            return
        }
        if let cached = readCachedLyric(song.id), LyricsLogic.usable(cached) {
            lyrics = LyricsLogic.parse(cached)
            currentLine = -1
            lyricsLoading = false
            updateCurrentLine(force: true)
            DiagLog.log("lyric", "cache hit \(song.name) lines=\(lyrics.count) fresh=\(autoLyricIsFresh(song.id))")
            if autoLyricIsFresh(song.id) {
                if needsLyricMatcherUpgrade(song.id) {
                    // 旧版“只按时长”缓存 → 后台用 四源综合打分 重排；先显示旧词，成功后无缝替换。
                    markLyricMatcherAttempt(song.id)
                    lyricsLoading = true
                    lyricsMessage = ""
                    fetchAutoLyric(song: song, gen: gen)
                }
                return
            }
            lyricsLoading = true
            lyricsMessage = ""
            fetchAutoLyric(song: song, gen: gen)
            return
        }

        lyrics = []
        currentLine = -1
        lyricsLoading = true
        lyricsMessage = "歌词加载中…"
        fetchAutoLyric(song: song, gen: gen)
    }

    /// 同步把远端较新的歌词/偏移合并回来后，只重读本地，不重新联网。
    /// 已下载 / 本地导入的歌曲读设备层（账号合并不能覆盖设备层）。
    /// 远端较新写回账号层后立即调用：当前播放页 / 底栏 / 锁屏歌词 / 当前歌 offset 立刻刷新。
    func reloadCurrentLyricsFromStore() {
        guard let cur = currentSong else { return }
        lyricLoadGeneration &+= 1
        let device = isDeviceOwnedSong(cur)
        lyricOffsetMs = offset(for: cur)
        var loaded: [LyricLine]?
        if device {
            if let chosen = deviceLyrics.chosen[cur.id], LyricsLogic.usable(chosen.text) {
                loaded = LyricsLogic.parse(chosen.text)
            } else if let auto = deviceLyrics.auto[cur.id], LyricsLogic.usable(auto.text) {
                loaded = LyricsLogic.parse(auto.text)
            }
        } else {
            if let chosen = chosenLyrics[cur.id], LyricsLogic.usable(chosen.text) {
                loaded = LyricsLogic.parse(chosen.text)
            } else if let cached = readCachedLyric(cur.id), LyricsLogic.usable(cached) {
                loaded = LyricsLogic.parse(cached)
            }
        }
        if let loaded {
            lyrics = loaded
            currentLine = -1
            lyricsLoading = false
            lyricsMessage = ""
        }
        // 即使没有新的 chosen/缓存（例如远端只改了 offset），也立刻按新 offset 重算当前句，
        // 并刷新锁屏 / 通知中心的当前歌词（updateCurrentLine → updateNowPlayingInfo）。
        // 设备层歌曲在这里仍只读设备层（账号层不覆盖设备层）。
        updateCurrentLine(force: true)
    }

    private func fetchAutoLyric(song: Song, gen: Int) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            // 等真实时长就绪（最多约 4 秒）再用“结尾时间最接近”的版本挑歌词。
            var waited = 0
            while waited < 16 && self.currentSong?.id == song.id && self.duration <= 0.5
                    && self.lyricsLoading && (self.isPlaying || self.isPreparing) {
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
                waited += 1
            }
            let title = self.displayTitle(song)
            let artist = self.displayArtist(song)
            let duration = self.currentSong?.id == song.id ? self.duration : 0
            let best = await LyricProviders.fetchBest(title: title, artist: artist, duration: duration)
            guard gen == self.lyricLoadGeneration, self.currentSong?.id == song.id else { return }
            if let best {
                let text = best.result.lyric
                self.storeAutoLyric(text, for: song)
                self.markLyricMatcherUpgraded(song.id)
                self.lyrics = LyricsLogic.parse(text)
                self.currentLine = -1
                self.lyricsLoading = false
                self.lyricsMessage = ""
                self.updateCurrentLine(force: true)
                DiagLog.log("lyric", "auto ok \(song.name) source=\(best.result.source) score=\(String(format: "%.2f", best.score.total)) lines=\(self.lyrics.count)")
            } else {
                self.lyricsLoading = false
                if self.lyrics.isEmpty { self.lyricsMessage = "没找到歌词，可点「换歌词」再搜" }
                DiagLog.log("lyric", "auto fail \(song.name)")
            }
        }
    }

    /// 每 0.25 秒由播放器调用；切歌、拖进度、偏移变化时也会直接调用。
    func updateCurrentLine(force: Bool = false) {
        guard !lyrics.isEmpty else {
            if currentLine != -1 {
                currentLine = -1
                updateNowPlayingInfo()   // 回到“无歌词”→ 锁屏第二行回落歌手
            }
            return
        }
        let time = progress + Double(lyricOffsetMs) / 1000.0
        let idx = LyricsLogic.index(at: time, lines: lyrics)
        if force || idx != currentLine {
            currentLine = idx
            // 当前歌词句变了：同步刷新锁屏 / 通知中心 / 控制中心的“正在播放”第二行。
            // 只在换句时刷新（不是 10Hz），所以不会给系统 NowPlaying 增加负担。
            updateNowPlayingInfo()
        }
    }

    // MARK: - Chosen lyrics / offset edits

    /// 手动换歌词 / 编辑后保存并立即显示。
    /// 已下载 / 本地导入：写设备级歌词层（+ 同名 .lrc）；登录且仍属当前账号库/收藏时再镜像账号层参与同步。
    /// 云盘在线歌曲：沿用账号级 chosen + 云同步。
    @discardableResult
    func useChosenLyric(song: Song, text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LyricsLogic.usable(trimmed) else {
            showToast("歌词需要带时间标签，例如 [00:12.00]歌词", isError: true)
            return false
        }
        let ts = nowMillis()
        let device = isDeviceOwnedSong(song)
        if device {
            deviceLyrics.chosen[song.id] = LyricRecord(id: song.id, text: trimmed + "\n", updatedAt: ts)
            saveDeviceLyrics()
            writeLyricSidecar(for: song, text: trimmed + "\n")
        }
        let mirror = !device || shouldMirrorDeviceLyric(song)
        if mirror {
            chosenLyrics[song.id] = LyricRecord(id: song.id, text: trimmed + "\n", updatedAt: ts)
            persistChosenLyrics()
            writeCachedLyric(trimmed, songId: song.id)
            markSyncDirtyAndSchedule()
        }
        if currentSong?.id == song.id {
            lyricLoadGeneration &+= 1
            lyrics = LyricsLogic.parse(trimmed)
            currentLine = -1
            lyricsLoading = false
            lyricsMessage = ""
            updateCurrentLine(force: true)
        }
        showToast(device ? "已使用这版歌词（本机）" : "已使用这版歌词")
        DiagLog.log("lyric", "chosen saved \(song.name) lines=\(lyrics.count) device=\(device) mirror=\(mirror)")
        return true
    }

    /// 歌词整体偏移 ±0.5 秒（毫秒计，正数让歌词更早出现）。不重载歌词。
    /// 已下载 / 本地导入写设备层；云盘在线歌曲写账号层。
    func adjustLyricOffset(deltaMs: Int) {
        guard let song = currentSong else { return }
        let old = offset(for: song)
        let newValue = max(-30000, min(30000, old + deltaMs))
        guard newValue != old else { return }
        lyricOffsetMs = newValue
        let ts = nowMillis()
        if isDeviceOwnedSong(song) {
            deviceLyrics.offsets[song.id] = OffsetRecord(id: song.id, offset: newValue, updatedAt: ts)
            saveDeviceLyrics()
            if shouldMirrorDeviceLyric(song) {
                lyricOffsets[song.id] = OffsetRecord(id: song.id, offset: newValue, updatedAt: ts)
                persistOffsets()
                markSyncDirtyAndSchedule()
            }
        } else {
            lyricOffsets[song.id] = OffsetRecord(id: song.id, offset: newValue, updatedAt: ts)
            persistOffsets()
            markSyncDirtyAndSchedule()
        }
        updateCurrentLine(force: true)
        DiagLog.log("lyric", "offset \(song.name) \(old) -> \(newValue)")
    }

    func resetLyricOffset() {
        guard let song = currentSong else { return }
        let old = offset(for: song)
        guard old != 0 else { return }
        lyricOffsetMs = 0
        let ts = nowMillis()
        if isDeviceOwnedSong(song) {
            deviceLyrics.offsets[song.id] = OffsetRecord(id: song.id, offset: 0, updatedAt: ts)
            saveDeviceLyrics()
            if shouldMirrorDeviceLyric(song) {
                lyricOffsets[song.id] = OffsetRecord(id: song.id, offset: 0, updatedAt: ts)
                persistOffsets()
                markSyncDirtyAndSchedule()
            }
        } else {
            lyricOffsets[song.id] = OffsetRecord(id: song.id, offset: 0, updatedAt: ts)
            persistOffsets()
            markSyncDirtyAndSchedule()
        }
        updateCurrentLine(force: true)
        DiagLog.log("lyric", "offset reset \(song.name)")
    }

    func setLyricColor(_ index: Int) {
        let clamped = max(0, min(5, index))
        if settings.lyricColorIndex != clamped { settings.lyricColorIndex = clamped }
    }

    // MARK: - Cache clearing (lyrics)

    func clearLyricCache() {
        let dir = AppPaths.metaDir(accountKey)
        var removed = 0
        if let files = try? AppPaths.fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files where f.pathExtension.lowercased() == "lrc" {
                try? AppPaths.fm.removeItem(at: f)
                removed += 1
            }
        }
        refreshCacheStats()
        showToast("已清空歌词缓存（\(removed) 个文件）")
    }
}
