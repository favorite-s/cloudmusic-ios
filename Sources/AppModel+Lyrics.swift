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

    // MARK: - Loading / displaying lyrics

    /// 切歌或同步更新后调用：先秒出已选/已缓存歌词，再决定是否联网抓自动歌词。
    func loadLyrics(for song: Song) {
        lyricLoadGeneration &+= 1
        let gen = lyricLoadGeneration
        lyricsMessage = ""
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
            if autoLyricIsFresh(song.id) { return }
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
    func reloadCurrentLyricsFromStore() {
        guard let cur = currentSong else { return }
        lyricLoadGeneration &+= 1
        lyricOffsetMs = lyricOffsets[cur.id]?.offset ?? 0
        if let chosen = chosenLyrics[cur.id], LyricsLogic.usable(chosen.text) {
            lyrics = LyricsLogic.parse(chosen.text)
            currentLine = -1
            lyricsLoading = false
            lyricsMessage = ""
            updateCurrentLine(force: true)
        } else if let cached = readCachedLyric(cur.id), LyricsLogic.usable(cached) {
            lyrics = LyricsLogic.parse(cached)
            currentLine = -1
            lyricsLoading = false
            lyricsMessage = ""
            updateCurrentLine(force: true)
        }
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
                self.writeCachedLyric(best.lyric, songId: song.id)
                self.lyrics = LyricsLogic.parse(best.lyric)
                self.currentLine = -1
                self.lyricsLoading = false
                self.lyricsMessage = ""
                self.updateCurrentLine(force: true)
                DiagLog.log("lyric", "auto ok \(song.name) source=\(best.source) lines=\(self.lyrics.count)")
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
            if currentLine != -1 { currentLine = -1 }
            return
        }
        let time = progress + Double(lyricOffsetMs) / 1000.0
        let idx = LyricsLogic.index(at: time, lines: lyrics)
        if force || idx != currentLine { currentLine = idx }
    }

    // MARK: - Chosen lyrics / offset edits

    /// 手动换歌词 / 编辑后保存：写入 chosen 并立即显示，触发云同步。
    @discardableResult
    func useChosenLyric(song: Song, text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LyricsLogic.usable(trimmed) else {
            showToast("歌词需要带时间标签，例如 [00:12.00]歌词", isError: true)
            return false
        }
        let ts = nowMillis()
        chosenLyrics[song.id] = LyricRecord(id: song.id, text: trimmed + "\n", updatedAt: ts)
        persistChosenLyrics()
        writeCachedLyric(trimmed, songId: song.id)
        if currentSong?.id == song.id {
            lyricLoadGeneration &+= 1
            lyrics = LyricsLogic.parse(trimmed)
            currentLine = -1
            lyricsLoading = false
            lyricsMessage = ""
            updateCurrentLine(force: true)
        }
        markSyncDirtyAndSchedule()
        showToast("已使用这版歌词")
        DiagLog.log("lyric", "chosen saved \(song.name) lines=\(lyrics.count)")
        return true
    }

    /// 歌词整体偏移 ±0.5 秒（毫秒计，正数让歌词更早出现）。不重载歌词。
    func adjustLyricOffset(deltaMs: Int) {
        guard let song = currentSong else { return }
        let old = lyricOffsets[song.id]?.offset ?? 0
        let newValue = max(-30000, min(30000, old + deltaMs))
        guard newValue != old else { return }
        lyricOffsetMs = newValue
        lyricOffsets[song.id] = OffsetRecord(id: song.id, offset: newValue, updatedAt: nowMillis())
        persistOffsets()
        updateCurrentLine(force: true)
        markSyncDirtyAndSchedule()
        DiagLog.log("lyric", "offset \(song.name) \(old) -> \(newValue)")
    }

    func resetLyricOffset() {
        guard let song = currentSong else { return }
        let old = lyricOffsets[song.id]?.offset ?? 0
        guard old != 0 else { return }
        lyricOffsetMs = 0
        lyricOffsets[song.id] = OffsetRecord(id: song.id, offset: 0, updatedAt: nowMillis())
        persistOffsets()
        updateCurrentLine(force: true)
        markSyncDirtyAndSchedule()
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
