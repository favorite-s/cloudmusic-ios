import Foundation
import AVFoundation
import MediaPlayer
import UIKit
import SwiftUI

extension AppModel {

    // MARK: - Public transport

    func playSong(_ song: Song, in songs: [Song]? = nil) {
        if let songs, !songs.isEmpty {
            queue = songs
            queueIndex = songs.firstIndex(where: { $0.id == song.id }) ?? 0
        } else if let idx = queue.firstIndex(where: { $0.id == song.id }) {
            queueIndex = idx
        } else {
            queue = [song]
            queueIndex = 0
        }
        if currentSong?.id == song.id {
            if isPreparing { return }
            if player != nil {
                if !isPlaying { resume() }
            } else {
                let at = pendingResumePosition ?? progress
                pendingResumePosition = nil
                startPlayback(song: song, autoplay: true, startAt: at)
            }
            return
        }
        shuffleHistory = []
        startPlayback(song: song, autoplay: true, startAt: nil)
    }

    func togglePlay() {
        guard let song = currentSong else { return }
        if isPreparing { return }
        if player == nil {
            if isPlaying { isPlaying = false; return }
            let at = pendingResumePosition ?? progress
            pendingResumePosition = nil
            startPlayback(song: song, autoplay: true, startAt: at)
            return
        }
        if isPlaying {
            pause()
        } else if duration > 1 && progress >= duration - 0.4 {
            seek(to: 0, resumeIfPaused: true)
        } else {
            resume()
        }
    }

    func resume() {
        guard currentSong != nil else { return }
        if player == nil {
            if currentSong != nil, let song = currentSong, !isPreparing {
                let at = pendingResumePosition ?? progress
                pendingResumePosition = nil
                startPlayback(song: song, autoplay: true, startAt: at)
            }
            return
        }
        activateAudioSession()
        player?.play()
        isPlaying = true
        updateNowPlayingInfo()
        savePlaybackState()
    }

    func pause() {
        guard currentSong != nil else { return }
        // 非播放页的 progress 是降频发布的（0.5s / 0.75s）；暂停前先抓一次精确播放位置，
        // 保证锁屏歌词行、断点、进度条停在真实位置。
        if let sec = player?.currentTime().seconds, sec.isFinite, sec >= 0 {
            progress = sec
            updateCurrentLine(force: true)
        }
        player?.pause()
        isPlaying = false
        updateNowPlayingInfo()
        savePlaybackState()
    }

    func next(auto: Bool = false) {
        guard let _ = currentSong else { return }
        if auto && playMode == .one {
            replayCurrent()
            return
        }
        guard !queue.isEmpty else { return }
        if queue.count == 1 {
            replayCurrent()
            return
        }
        let nextIndex: Int
        if playMode == .shuffle {
            let candidates = (0..<queue.count).filter { $0 != queueIndex }
            nextIndex = candidates.randomElement() ?? ((queueIndex + 1) % queue.count)
            shuffleHistory.append(queueIndex)
            if shuffleHistory.count > 60 { shuffleHistory.removeFirst(shuffleHistory.count - 60) }
        } else {
            nextIndex = (queueIndex + 1) % queue.count
        }
        queueIndex = nextIndex
        startPlayback(song: queue[nextIndex], autoplay: true, startAt: nil)
    }

    func previous() {
        guard let _ = currentSong else { return }
        if progress > 3.0 || queue.count <= 1 {
            seek(to: 0, resumeIfPaused: true)
            return
        }
        if playMode == .shuffle {
            var idx = queueIndex
            while let last = shuffleHistory.popLast() {
                if last >= 0, last < queue.count, last != queueIndex { idx = last; break }
            }
            if idx == queueIndex {
                let candidates = (0..<queue.count).filter { $0 != queueIndex }
                idx = candidates.randomElement() ?? ((queueIndex - 1 + queue.count) % queue.count)
            }
            queueIndex = idx
            startPlayback(song: queue[idx], autoplay: true, startAt: nil)
            return
        }
        let prevIndex = (queueIndex - 1 + queue.count) % queue.count
        queueIndex = prevIndex
        startPlayback(song: queue[prevIndex], autoplay: true, startAt: nil)
    }

    /// 进度条/歌词点击跳转。暂停时提交进度会直接开始播放（与电脑版一致）。
    func seek(to seconds: Double, resumeIfPaused: Bool = true) {
        guard let song = currentSong else { return }
        let upper = duration > 0 ? duration : max(seconds, 0)
        let target = max(0, min(seconds, upper))
        if player == nil {
            progress = target
            pendingResumePosition = target
            savePlaybackState()
            if resumeIfPaused {
                startPlayback(song: song, autoplay: true, startAt: target)
            }
            return
        }
        let wasPaused = !isPlaying
        progress = target
        updateCurrentLine(force: true)
        let cm = CMTime(seconds: target, preferredTimescale: 600)
        player?.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if resumeIfPaused && wasPaused {
                    self.player?.play()
                    self.isPlaying = true
                }
                self.savePlaybackState()
                self.updateNowPlayingInfo()
            }
        }
        if resumeIfPaused && wasPaused {
            isPlaying = true
            updateNowPlayingInfo()
        }
    }

    func cyclePlayMode() {
        let all: [PlayMode] = [.order, .shuffle, .one]
        let idx = all.firstIndex(of: playMode) ?? 0
        playMode = all[(idx + 1) % all.count]
        shuffleHistory = []
        playbackSnapshot.mode = playMode.rawValue
        StoreIO.save(playbackSnapshot, to: AppPaths.playback)
        showToast("播放模式：\(playModeName)")
        updateNowPlayingInfo()
        DiagLog.log("player", "mode=\(playMode.rawValue)")
    }

    var playModeName: String {
        switch playMode {
        case .order: return "顺序播放"
        case .shuffle: return "随机播放"
        case .one: return "单曲循环"
        }
    }

    /// 下一首（不改状态；用于预加载/缓存）。
    func peekNextSong() -> Song? {
        guard queue.count > 1, playMode != .one, playMode != .shuffle else { return nil }
        let next = queue[(queueIndex + 1) % queue.count]
        if next.id == currentSong?.id { return nil }
        return next
    }

    private func replayCurrent() {
        guard let song = currentSong else { return }
        if player == nil {
            progress = 0
            pendingResumePosition = 0
            startPlayback(song: song, autoplay: true, startAt: 0)
            return
        }
        progress = 0
        updateCurrentLine(force: true)
        player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.player?.play()
                self.isPlaying = true
                self.updateNowPlayingInfo()
            }
        }
        isPlaying = true
        updateNowPlayingInfo()
    }

    // MARK: - Starting playback

    /// LX 在线试听：不改队列 / 不写曲库，直接用解析好的 URL 播放；currentSong 是临时 lx: 歌曲。
    func playOnlineSong(_ song: Song, url: URL) {
        startPlayback(song: song, autoplay: true, startAt: 0)
    }

    private func startPlayback(song: Song, autoplay: Bool, startAt: Double?) {
        let gen = loadGeneration &+ 1
        loadGeneration = gen
        teardownPlayer()

        currentSong = song
        isPlaying = false
        isPreparing = true
        startSeekPending = false
        playbackError = nil
        progress = max(0, startAt ?? 0)
        duration = 0
        streamRetryCount = 0
        pendingResumePosition = nil
        playbackSaveCounter = 0
        lastProgressPublishAt = 0

        lyricOffsetMs = offset(for: song)
        currentCover = CoverStore.shared.cached(song)
        currentCoverTint = currentCover?.dominantTint ?? Color(hex: 0x2B5BFF)
        if !isOnlineSong(song) {
            recordRecent(song)
            loadCoverForCurrent(song, gen: gen)
        }
        loadLyrics(for: song)
        if !isOnlineSong(song) { savePlaybackState() }
        updateNowPlayingInfo()

        if isOnlineSong(song), let onlineURL = onlineStreamURLs[song.id] {
            DiagLog.log("player", "online lx source \(song.name)")
            beginPlayback(url: onlineURL, isLocal: true, autoplay: autoplay, startAt: startAt, gen: gen)
            return
        }

        if let local = localAudioURL(for: song) {
            DiagLog.log("player", "local source \(song.name)")
            beginPlayback(url: local, isLocal: true, autoplay: autoplay, startAt: startAt, gen: gen)
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let url = try await self.resolvePlaybackURL(for: song)
                guard gen == self.loadGeneration, self.currentSong?.id == song.id else { return }
                self.beginPlayback(url: url, isLocal: false, autoplay: autoplay, startAt: startAt, gen: gen)
            } catch let e as CloudError where e.isSessionExpired {
                guard gen == self.loadGeneration else { return }
                self.isPreparing = false
                self.isPlaying = false
                self.playbackError = e.localizedDescription
                self.handleSessionExpired()
            } catch {
                guard gen == self.loadGeneration else { return }
                self.isPreparing = false
                self.isPlaying = false
                self.playbackError = error.localizedDescription
                self.showToast("播放失败：\(error.localizedDescription)", isError: true)
                DiagLog.log("player", "resolve fail \(song.name): \(error.localizedDescription)")
            }
        }
    }

    private func resolvePlaybackURL(for song: Song) async throws -> URL {
        if let hit = prefetchedURLs.removeValue(forKey: song.id),
           Date().timeIntervalSince(hit.at) < 120 {
            return hit.url
        }
        return try await CloudClient.shared.resolveStreamURL(fileId: song.id)
    }

    private func beginPlayback(url: URL, isLocal: Bool, autoplay: Bool, startAt: Double?, gen: Int) {
        guard gen == loadGeneration, let song = currentSong else { return }
        currentStreamURL = url

        let asset: AVURLAsset
        if isLocal {
            let headers = currentSong.flatMap { onlineStreamHeaders[$0.id] } ?? [:]
            if !headers.isEmpty {
                // LX 试听直链可能需要 UA / Referer；用 AVURLAsset 的 HTTP 头选项直接播放。
                asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
            } else {
                asset = AVURLAsset(url: url)
            }
            streamLoader = nil
        } else {
            let (a, loader) = StreamLoader.makeAsset(for: url, cookie: SessionStore.shared.cookieHeader())
            asset = a
            streamLoader = loader
        }

        let item = AVPlayerItem(asset: asset)
        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = true
        playerItem = item
        player = p
        isPlaying = autoplay
        isPreparing = true

        let target = max(0, startAt ?? 0)
        activateAudioSession()
        attachPlayerObservers(player: p, item: item, gen: gen)

        if target > 0.5 {
            startSeekPending = true
            let cm = CMTime(seconds: target, preferredTimescale: 600)
            p.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, gen == self.loadGeneration else { return }
                    self.startSeekPending = false
                    self.isPreparing = false
                    self.progress = target
                    self.updateCurrentLine(force: true)
                    if autoplay, self.isPlaying { p.play() }
                    self.updateNowPlayingInfo()
                }
            }
        } else if autoplay {
            p.play()
        }

        DiagLog.log("player", "begin \(song.name) local=\(isLocal) autoplay=\(autoplay) start=\(String(format: "%.1f", target))")
        // LX 在线试听是临时 lx: 歌：不预取云盘下一首 / 不写缓存（否则会拿云盘 queue 的下一首去解析，
        // 在无登录 / 会话失效时甚至触发 handleSessionExpired，把试听打断并登出）。
        if !isOnlineSong(song) {
            prefetchNextStreamURL()
            if settings.preload { cacheCurrentIfNeeded() }
        }
        updateNowPlayingInfo()
    }

    private func attachPlayerObservers(player p: AVPlayer, item: AVPlayerItem, gen: Int) {
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                self?.handleItemStatus(item, gen: gen)
            }
        }
        // 2.3.5：观察器频率对齐 Android 歌词循环的 60ms —— 但 handleTick 里 progress 仍按页面降频发布
        //（播放页 0.25s 一次 + 换行当拍强制一次；列表 1.0s；设置前台冻结）。
        // 所以高频 tick 只用来“卡准换行”，不会让整个 AppModel 16Hz 失效（旧版 0.1s 的卡顿根因已由发布节流隔离）。
        let interval = CMTime(seconds: 0.06, preferredTimescale: 600)
        timeObserver = p.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                self?.handleTick(time, gen: gen)
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleTrackEnded(gen: gen)
            }
        }
        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
        ) { [weak self] note in
            let err = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor [weak self] in
                self?.handlePlaybackFailure(error: err, gen: gen)
            }
        }
    }

    private func teardownPlayer() {
        if let t = timeObserver, let p = player {
            p.removeTimeObserver(t)
        }
        timeObserver = nil
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let e = endObserver {
            NotificationCenter.default.removeObserver(e)
            endObserver = nil
        }
        if let f = failObserver {
            NotificationCenter.default.removeObserver(f)
            failObserver = nil
        }
        player?.pause()
        player = nil
        playerItem = nil
        streamLoader = nil
        startSeekPending = false
    }

    private func handleItemStatus(_ item: AVPlayerItem, gen: Int) {
        guard gen == loadGeneration, let cur = playerItem, cur === item else { return }
        switch item.status {
        case .readyToPlay:
            if !startSeekPending { isPreparing = false }
            let d = item.duration.seconds
            if d.isFinite, d > 0 { duration = d }
            if isPlaying { player?.play() }
            updateNowPlayingInfo()
        case .failed:
            handlePlaybackFailure(error: item.error, gen: gen)
        default:
            break
        }
    }

    private func handleTick(_ time: CMTime, gen: Int) {
        guard gen == loadGeneration else { return }
        if let item = playerItem {
            let d = item.duration.seconds
            if d.isFinite, d > 0, abs(d - duration) > 0.2 { duration = d }
        }
        if isPreparing || startSeekPending { return }
        let sec = time.seconds
        if sec.isFinite, sec >= 0 {
            let now = Date().timeIntervalSince1970
            let offsetSec = Double(lyricOffsetMs) / 1000.0
            // 2.3.5 对齐 Android PlayerActivity 的 60ms 歌词循环：
            // 播放页可见时，每 tick 用“此刻真实播放位置 + 偏移”判断换行（不再等 0.25s 的 progress 发布），
            // 换行当拍强制发布一次 progress 作为新的扫光锚点 —— 换行/扫光起算最多晚约 60ms（旧版最晚 250ms）。
            var lineChanged = false
            if isPlayerPresented {
                let idx = LyricsLogic.index(at: sec + offsetSec, lines: lyrics)
                if idx != currentLine {
                    currentLine = idx
                    lineChanged = true
                    updateNowPlayingInfo()
                }
            }
            if abs(sec - progress) > 0.05 || (isPlayerPresented && lineChanged) {
                // 性能：progress 是 @Published（AppModel 是 EnvironmentObject），每发布一次会让
                // 整个 SettingsView / 列表重算。
                // 2.3.3：设置页在前台时 **完全不发布** progress（设置页无 PlayerBar；滚动不再被每秒重算打断）。
                // 设置页退后台/锁屏时 appIsActive=false → 恢复 0.25s 发布，锁屏歌词照常更新。
                // 列表页 1.0s 发布（底栏歌词视图每帧自己换行 + 扫光，不再等 progress）；播放页 0.25s 跟手。
                let settingsForeground = page == .settings && appIsActive
                // 2.3.4：列表正在被拖动 / 滚动 / 左右翻页（libraryPager 被动 DragGesture）时暂停发布，
                // 避免每 1s 的页体重算恰好撞上原生分页动画；松手 0.65s 后自动恢复。
                let dragSuppressed = !isPlayerPresented && now < interactionSuppressUntil
                // 2.3.9：搜索框正在编辑（键盘/输入法组合中）时也不发布 progress —— 打字期间整页零重算；
                // 失焦后下一 tick 立刻恢复；退后台 appIsActive=false 仍更新锁屏歌词，打开播放器不受影响。
                let searchEditing = isSearchEditing && appIsActive && !isPlayerPresented
                if !settingsForeground, !dragSuppressed, !searchEditing {
                    let minInterval: TimeInterval = isPlayerPresented ? 0.25 : (page == .settings ? 0.25 : 1.0)
                    let forceLinePublish = isPlayerPresented && lineChanged
                    if forceLinePublish || now - lastProgressPublishAt >= minInterval {
                        lastProgressPublishAt = now
                        progress = sec
                        if !isPlayerPresented { updateCurrentLine() }
                    }
                }
            }
            playbackSaveCounter += 1
            if playbackSaveCounter >= 17 {   // 60ms × 17 ≈ 1s 落盘
                playbackSaveCounter = 0
                savePlaybackState()
            }
        }
    }

    private func handleTrackEnded(gen: Int) {
        guard gen == loadGeneration else { return }
        DiagLog.log("player", "ended \(currentSong?.name ?? "?") mode=\(playMode.rawValue)")
        if playMode == .one {
            replayCurrent()
            return
        }
        next(auto: true)
    }

    private func handlePlaybackFailure(error: Error?, gen: Int) {
        guard gen == loadGeneration else { return }
        let message = error?.localizedDescription ?? "播放失败"
        DiagLog.log("player", "fail \(currentSong?.name ?? "?") retry=\(streamRetryCount): \(message)")
        if let song = currentSong, isOnlineSong(song) {
            // LX 试听失败：不要走云盘 resolve 重试（lx: 不是云盘文件，重试只会拿到 401 并触发登出）。
            isPreparing = false
            startSeekPending = false
            isPlaying = false
            playbackError = message
            showToast("LX 试听失败：\(message)", isError: true)
            DiagLog.log("online", "play fail \(song.id): \(message)")
            return
        }
        guard streamRetryCount < 2, let song = currentSong else {
            isPreparing = false
            startSeekPending = false
            isPlaying = false
            playbackError = message
            showToast("播放失败：\(message)", isError: true)
            return
        }
        streamRetryCount += 1
        let pos = progress
        let wantPlay = isPlaying
        let retryGen = loadGeneration
        teardownPlayer()
        isPreparing = true
        playbackError = nil

        Task { @MainActor [weak self] in
            guard let self else { return }
            self.prefetchedURLs.removeValue(forKey: song.id)
            do {
                let url = try await CloudClient.shared.resolveStreamURL(fileId: song.id)
                guard retryGen == self.loadGeneration, self.currentSong?.id == song.id else { return }
                self.beginPlayback(url: url, isLocal: false, autoplay: wantPlay, startAt: pos, gen: retryGen)
            } catch let e as CloudError where e.isSessionExpired {
                guard retryGen == self.loadGeneration else { return }
                self.isPreparing = false
                self.isPlaying = false
                self.playbackError = e.localizedDescription
                self.handleSessionExpired()
            } catch {
                guard retryGen == self.loadGeneration else { return }
                self.isPreparing = false
                self.isPlaying = false
                self.playbackError = error.localizedDescription
                self.showToast("播放失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    // MARK: - Prefetch / cover

    private func prefetchNextStreamURL() {
        guard authState == .loggedIn, let next = peekNextSong() else { return }
        if localAudioURL(for: next) != nil { return }
        if let hit = prefetchedURLs[next.id], Date().timeIntervalSince(hit.at) < 60 { return }
        Task { @MainActor [weak self] in
            guard let self, self.authState == .loggedIn else { return }
            if let url = try? await CloudClient.shared.resolveStreamURL(fileId: next.id) {
                guard self.currentSong != nil else { return }
                self.prefetchedURLs[next.id] = (url, Date())
            }
        }
    }

    private func loadCoverForCurrent(_ song: Song, gen: Int) {
        let cached = CoverStore.shared.cached(song)
        currentCover = cached
        if let cached { currentCoverTint = cached.dominantTint }
        updateNowPlayingInfo()
        Task { @MainActor [weak self] in
            let image = await CoverStore.shared.load(song)
            guard let self, gen == self.loadGeneration, self.currentSong?.id == song.id else { return }
            if let image {
                self.currentCover = image
                self.currentCoverTint = image.dominantTint
                self.updateNowPlayingInfo()
            }
        }
    }

    // MARK: - Stop / restore / persist

    func stopPlayback(clearCurrent: Bool) {
        loadGeneration &+= 1
        teardownPlayer()
        isPlaying = false
        isPreparing = false
        playbackError = nil
        if clearCurrent {
            isPlayerPresented = false
            isLyricsPage = false
            currentSong = nil
            queue = []
            queueIndex = 0
            progress = 0
            duration = 0
            lyrics = []
            currentLine = -1
            lyricsLoading = false
            lyricsMessage = ""
            currentCover = nil
            currentCoverTint = Color(hex: 0x2B5BFF)
            lyricOffsetMs = 0
            pendingResumePosition = nil
            shuffleHistory = []
            lyricLoadGeneration &+= 1
            playbackSnapshot = PlaybackSnapshot(mode: playMode.rawValue)
            try? AppPaths.fm.removeItem(at: AppPaths.playback)
            updateNowPlayingInfo()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        } else {
            savePlaybackState()
        }
    }

    func savePlaybackState() {
        guard let song = currentSong, !isOnlineSong(song) else { return }
        playbackSnapshot = PlaybackSnapshot(songId: song.id, songName: song.name,
                                             position: progress, mode: playMode.rawValue,
                                             updatedAt: nowMillis())
        StoreIO.save(playbackSnapshot, to: AppPaths.playback)
    }

    func savePlaybackOnBackground() {
        if currentSong != nil { savePlaybackState() }
    }

    /// 启动时恢复上次歌曲与断点（只显示底部播放条，不自动播放）。
    func restorePlaybackIfNeeded() {
        guard authState == .loggedIn, currentSong == nil else { return }
        let snap = playbackSnapshot
        guard snap.songId != nil || snap.songName != nil else { return }
        var found: Song?
        if let id = snap.songId {
            if let hit = songs.first(where: { $0.id == id }) { found = hit }
            else if let hit = downloadedDoneSongs().first(where: { $0.id == id }) { found = hit }
            else if let hit = localSongs.first(where: { $0.id == id }) { found = hit }
        }
        if found == nil, let name = snap.songName {
            found = songs.first(where: { $0.name == name })
                ?? downloadedDoneSongs().first(where: { $0.name == name })
                ?? localSongs.first(where: { $0.name == name })
        }
        guard let song = found else { return }
        // 只有仍属于当前云盘库的歌曲才检查「已删除」；下载 / 本地导入仍可恢复 / 播放。
        if songs.contains(where: { $0.id == song.id }), isDeleted(song) { return }

        currentSong = song
        progress = max(0, snap.position)
        pendingResumePosition = progress
        duration = 0
        isPlaying = false
        isPreparing = false
        playbackError = nil
        lyrics = []
        currentLine = -1
        lyricOffsetMs = offset(for: song)
        playMode = PlayMode(rawValue: snap.mode) ?? .order

        if plan.local.contains(where: { $0.id == song.id }) {
            queue = plan.local
            queueIndex = plan.local.firstIndex(where: { $0.id == song.id }) ?? 0
        } else if localSongs.contains(where: { $0.id == song.id }) {
            queue = localSongs
            queueIndex = localSongs.firstIndex(where: { $0.id == song.id }) ?? 0
        } else if downloads.contains(where: { $0.songId == song.id && $0.state == .done }) {
            let done = downloadedDoneSongs()
            queue = done
            queueIndex = done.firstIndex(where: { $0.id == song.id }) ?? 0
        } else {
            queue = [song]
            queueIndex = 0
        }
        recordRecent(song)
        // 2.3.10：applyAccountIdentity 已 build 过 plan/双页；恢复上次播放只设 currentSong/queue/歌词，
        // 不改 songs/favorites/deleted，无需再 rebuildDisplay（旧版启动这里再花 ~1.3s）。
        currentCover = CoverStore.shared.cached(song)
        if let currentCover { currentCoverTint = currentCover.dominantTint }
        loadCoverForCurrent(song, gen: loadGeneration)
        loadLyrics(for: song)
        DiagLog.log("player", "restored \(song.name) at \(String(format: "%.1f", progress))s paused")
        locateCurrentIfPossible()
    }

    // MARK: - Now Playing info / remote commands / session

    /// 锁屏 / 通知中心 / 控制中心的“正在播放”第二行（系统 Artist 位）显示**当前歌词**。
    /// iOS 的 MPNowPlayingInfoCenter 没有独立歌词行展示字段（`MPMediaItemPropertyLyrics` 不显示），
    /// 所以有当前句时把 Artist 换成当前 lyric；无歌词 / 还没到第一句时回落到歌手。
    /// 完整歌词也写入 MPMediaItemPropertyLyrics，歌手保留在 AlbumTitle 位（车机等部分界面可见）。
    private func nowPlayingSubtitle(for song: Song) -> String {
        if currentLine >= 0, currentLine < lyrics.count {
            let line = lyrics[currentLine].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty { return line }
        }
        return displayArtist(song)
    }

    func updateNowPlayingInfo() {
        guard let song = currentSong else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        let subtitle = nowPlayingSubtitle(for: song)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: displayTitle(song),
            MPMediaItemPropertyArtist: subtitle,
            MPMediaItemPropertyAlbumTitle: displayArtist(song),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: progress,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            // 明确声明这是音频媒体会话：iOS 26 上系统“正在播放 / 灵动岛”对媒体类型缺失时
            // 可能出现点按无法回到 App 的问题（社区对 now-playing 的 hardening 做法）。
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let cover = currentCover {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: cover.size) { _ in cover }
        }
        let fullLyrics = lyrics.map { $0.text }.joined(separator: "\n")
        if !fullLyrics.isEmpty { info[MPMediaItemPropertyLyrics] = fullLyrics }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        if #available(iOS 13.0, *) {
            MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        }
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }

    func setupSystemObservers() {
        guard !hasSetupObservers else { return }
        hasSetupObservers = true

        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlay() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let pos = e.positionTime
            Task { @MainActor in self?.seek(to: pos, resumeIfPaused: false) }
            return .success
        }

        let it = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let info = note.userInfo
            let rawType = (info?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue ?? 0
            let rawOpts = (info?[AVAudioSessionInterruptionOptionKey] as? NSNumber)?.uintValue ?? 0
            Task { @MainActor [weak self] in
                guard let self else { return }
                let type = AVAudioSession.InterruptionType(rawValue: rawType)
                if type == .began {
                    self.wasInterruptedWhilePlaying = self.isPlaying
                    self.pause()
                } else if type == .ended {
                    let opts = AVAudioSession.InterruptionOptions(rawValue: rawOpts)
                    if opts.contains(.shouldResume), self.wasInterruptedWhilePlaying {
                        self.resume()
                    }
                    self.wasInterruptedWhilePlaying = false
                }
            }
        }
        systemObservers.append(it)

        let bg = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.savePlaybackOnBackground() }
        }
        systemObservers.append(bg)
        let term = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.savePlaybackOnBackground() }
        }
        systemObservers.append(term)
    }
}
