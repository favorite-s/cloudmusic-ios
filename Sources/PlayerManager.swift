import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit

final class PlayerManager: ObservableObject {
    static let shared = PlayerManager()

    @Published var current: Song?
    @Published var isPlaying = false
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var duration: Double = 0
    @Published var errorMessage: String?
    @Published var cover: UIImage?
    @Published var lyrics: [LyricLine] = []
    @Published var currentLine: Int = -1

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var streamLoader: StreamLoader?
    private var playlist: [Song] = []
    private var index = 0
    private var isSeeking = false
    private var lyricsCache: [String: [LyricLine]] = [:]

    private init() {
        setupRemoteCommands()
    }

    func streamDiagnostics() -> [String: Any] {
        var info: [String: Any] = [:]
        if let loader = streamLoader {
            info["status"] = loader.lastStatus
            info["host"] = loader.sourceHost
            info["scheme"] = loader.sourceScheme
            info["error"] = loader.lastError
        }
        info["itemStatus"] = player?.currentItem?.status.rawValue ?? -1
        if let error = player?.currentItem?.error {
            info["itemError"] = error.localizedDescription
        }
        return info
    }

    func play(song: Song, playlist songs: [Song]) {
        playlist = songs.isEmpty ? [song] : songs
        index = playlist.firstIndex(where: { $0.id == song.id }) ?? 0
        load(song: song)
    }

    func toggle() {
        if isPlaying { pause() } else { resume() }
    }

    func resume() {
        player?.play()
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func next() {
        guard !playlist.isEmpty else { return }
        index = (index + 1) % playlist.count
        load(song: playlist[index])
    }

    func previous() {
        guard !playlist.isEmpty else { return }
        if progress > 3 {
            seek(to: 0)
            return
        }
        index = (index - 1 + playlist.count) % playlist.count
        load(song: playlist[index])
    }

    func seek(to seconds: Double) {
        guard let player = player else { return }
        isSeeking = true
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) { [weak self] _ in
            DispatchQueue.main.async {
                self?.isSeeking = false
                self?.updateLyricsIndex()
            }
        }
        progress = seconds
        updateLyricsIndex()
    }

    private func load(song: Song) {
        current = song
        isLoading = true
        isPlaying = false
        errorMessage = nil
        progress = 0
        duration = 0
        cover = CoverStore.shared.cached(song.id)
        lyrics = lyricsCache[song.id] ?? []
        currentLine = -1
        configureAudioSession()
        let fileId = song.id
        Task {
            do {
                let url = try await Cloud189API.shared.streamURL(fileId: fileId)
                DispatchQueue.main.async {
                    self.startPlayback(url: url, song: song)
                }
                await self.loadMetadata(url: url, song: song)
            } catch {
                DispatchQueue.main.async {
                    self.isLoading = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func loadMetadata(url: URL, song: Song) async {
        let headTask = Task<Data?, Never> {
            try? await Cloud189API.shared.headBytes(url: url, count: 196608)
        }
        let info = await Lyrics.lookup(title: song.title, artist: song.artist)
        let head = await headTask.value

        var lyricText: String?
        if let head = head {
            lyricText = Lyrics.embedded(in: head)
        }
        if lyricText == nil {
            lyricText = info.lyric
        }

        var lines: [LyricLine] = []
        if let text = lyricText {
            lines = Lyrics.parseLRC(text)
        }

        var image = CoverStore.shared.cached(song.id)
        if image == nil, let coverURL = info.coverURL {
            image = await CoverStore.shared.image(from: coverURL, key: song.id)
        }
        if image == nil {
            image = await CoverStore.shared.iTunesCover(title: song.title, artist: song.artist, key: song.id)
        }

        let finalLines = lines
        let finalImage = image
        DispatchQueue.main.async {
            guard self.current?.id == song.id else { return }
            if !finalLines.isEmpty {
                self.lyricsCache[song.id] = finalLines
                self.lyrics = finalLines
                self.updateLyricsIndex()
            }
            if let finalImage = finalImage {
                self.cover = finalImage
                self.updateNowPlaying()
            }
        }
    }

    private func startPlayback(url: URL, song: Song) {
        if let observer = timeObserver, let old = player {
            old.removeTimeObserver(observer)
        }
        timeObserver = nil
        player?.pause()
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil

        let (asset, loader) = StreamLoader.makeAsset(for: url)
        streamLoader = loader
        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.automaticallyWaitsToMinimizeStalling = true
        player = newPlayer

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            DispatchQueue.main.async {
                self?.isLoading = false
                self?.isPlaying = false
                self?.errorMessage = item.error?.localizedDescription ?? "播放失败"
            }
        }

        attachObservers(to: newPlayer, item: item)
        newPlayer.play()
        isPlaying = true
        isLoading = false
        updateNowPlaying()
        prefetchNext()

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self else { return }
            let seconds = item.duration.seconds
            if seconds.isFinite && seconds > 0 {
                self.duration = seconds
                self.updateNowPlaying()
            }
        }
    }

    private func attachObservers(to player: AVPlayer, item: AVPlayerItem) {        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self = self else { return }
            let seconds = time.seconds
            if seconds.isFinite && seconds >= 0 && !self.isSeeking {
                self.progress = seconds
                self.updateLyricsIndex()
            }
            let total = item.duration.seconds
            if total.isFinite && total > 0 {
                self.duration = total
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.next()
        }
    }

    private func prefetchNext() {
        guard playlist.count > 1 else { return }
        let nextIndex = (index + 1) % playlist.count
        let next = playlist[nextIndex]
        guard StreamURLCache.shared.url(for: next.id) == nil else { return }
        Task.detached(priority: .utility) {
            _ = try? await Cloud189API.shared.streamURL(fileId: next.id)
        }
    }

    private func updateLyricsIndex() {
        guard !lyrics.isEmpty else {
            if currentLine != -1 { currentLine = -1 }
            return
        }
        var found = -1
        for (offset, line) in lyrics.enumerated() {
            if line.time <= progress + 0.2 {
                found = offset
            } else {
                break
            }
        }
        if found != currentLine {
            currentLine = found
        }
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }

    private func updateNowPlaying() {
        guard let song = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.displayTitle,
            MPMediaItemPropertyArtist: song.displayArtist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: progress,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let image = cover {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.previous() }
            return .success
        }
    }
}
