import SwiftUI
import UIKit

/// 只在模拟器截图 / UI 走查时使用：`-uiDemo -uiScreen main|favorites|player|lyrics|settings|...`。
/// 不参与正常登录流程，不会联系云盘或同步。
enum DemoSupport {
    static var isDemo: Bool { ProcessInfo.processInfo.arguments.contains("-uiDemo") }

    static var screen: String {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-uiScreen"), i + 1 < args.count { return args[i + 1] }
        return "main"
    }

    static var themeArg: String? {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-uiTheme"), i + 1 < args.count { return args[i + 1] }
        return nil
    }

    static var settingsAnchor: String? {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-uiSettingsAnchor"), i + 1 < args.count { return args[i + 1] }
        return nil
    }

    static let songs: [Song] = [
        Song(id: "demo-01", name: "许嵩 - 摄影艺术.mp3", size: 12_900_000),
        Song(id: "demo-02", name: "许嵩 - YTW.mp3", size: 3_100_000),
        Song(id: "demo-03", name: "杨清柠 - 四年半.mp3", size: 3_600_000),
        Song(id: "demo-04", name: "青狐媚.mp3", size: 3_600_000),
        Song(id: "demo-05", name: "天涯明月刀.mp3", size: 5_000_000),
        Song(id: "demo-06", name: "周深 - 起风了.mp3", size: 4_800_000),
        Song(id: "demo-07", name: "许嵩 - 清明雨上.mp3", size: 4_200_000),
        Song(id: "demo-08", name: "王建房 - 在人间.mp3", size: 22_500_000),
        Song(id: "demo-09", name: "许嵩 - 如果当时.mp3", size: 4_500_000),
        Song(id: "demo-10", name: "许嵩 - 断桥残雪.mp3", size: 4_100_000),
        Song(id: "demo-11", name: "许嵩 - 半城烟沙.mp3", size: 4_300_000),
        Song(id: "demo-12", name: "许嵩 - 庐州月.mp3", size: 4_000_000),
        Song(id: "demo-13", name: "许嵩 - 素颜 (Live).mp3", size: 4_900_000),
        Song(id: "demo-14", name: "许嵩 - 素颜.flac", size: 32_000_000),
        Song(id: "demo-15", name: "陈奕迅 - 十年.mp3", size: 4_700_000),
        Song(id: "demo-16", name: "朴树 - 平凡之路.mp3", size: 5_400_000),
        Song(id: "demo-17", name: "许嵩 - 幻听.mp3", size: 4_600_000),
        Song(id: "demo-18", name: "许嵩 - 雅俗共赏.mp3", size: 4_200_000),
        Song(id: "demo-19", name: "许嵩 - 有何不可.mp3", size: 4_100_000),
        Song(id: "demo-20", name: "许嵩 - 玫瑰花的葬礼.mp3", size: 4_000_000)
    ]

    static let favoriteIndexes = [0, 3, 5, 7, 12]
    static let deletedIndexes = [16]
    static let downloadIndexes = [1, 2]
    static let recentIndexes = [0, 7, 5, 3, 1, 9, 14, 11]

    static let lyricsText = """
    [00:00.00]云盘音乐 · 演示歌词
    [00:04.00]（演示占位歌词 · 非真实歌曲歌词）
    [00:10.00]云在远山之上慢慢走
    [00:17.00]风把旧时光轻轻吹皱
    [00:24.00]我把一首歌放进傍晚
    [00:31.00]让它陪路灯亮到最后
    [00:38.00]走过的路都变成风景
    [00:45.00]唱过的歌都留在心头
    [00:52.00]若你也听见这段旋律
    [00:59.00]就当作一次无声的问候
    [01:06.00]夜色落在安静的街口
    [01:13.00]星光在长长的河里游
    [01:20.00]把心事折成一只小船
    [01:27.00]顺着歌声漂向以后
    [01:34.00]也许明天会有新的雨
    [01:41.00]也许晴天会停在午后
    [01:48.00]此刻只想把音量调低
    [01:55.00]听时间从指尖慢慢流
    [02:02.00]云在远山之上慢慢走
    [02:09.00]风把旧时光轻轻吹皱
    [02:16.00]若你也听见这段旋律
    [02:23.00]就当作一次无声的问候
    [02:30.00]（演示歌词结束）
    """

    static let palettes: [[UInt32]] = [
        [0x1E3C72, 0x2A5298, 0x7F7FD5],
        [0x42275A, 0x734B6D, 0x2C3E50],
        [0x0F2027, 0x203A43, 0x2C5364],
        [0x833AB4, 0xFD1D1D, 0xFCB045],
        [0x134E5E, 0x71B280, 0x2C3E50],
        [0x2C3E50, 0x4CA1AF, 0x8E54E9],
        [0x3A1C71, 0xD76D77, 0xFFAF7B],
        [0x141E30, 0x243B55, 0x4B6CB7],
        [0x1D976C, 0x93F9B9, 0x159957],
        [0x41295A, 0x2F0743, 0x654EA3],
        [0x243B55, 0x141E30, 0x8E54E9],
        [0x6A3093, 0xA044FF, 0x2C3E50],
        [0x164E63, 0x083344, 0x06B6D4],
        [0x7F1D1D, 0x450A0A, 0xF59E0B],
        [0x1E3A8A, 0x172554, 0x60A5FA],
        [0x365314, 0x1A2E05, 0xA3E635],
        [0x3B0764, 0x581C87, 0xE879F9],
        [0x0C4A6E, 0x075985, 0x38BDF8],
        [0x4C1D95, 0x2E1065, 0xC4B5FD],
        [0x7C2D12, 0x431407, 0xFB923C]
    ]

    /// 歌词搜索卡片预览截图用的固定结果（不联网、可重复）。
    static let lyricSearchDemoResults: [LyricSearchResult] = [
        LyricSearchResult(source: "LRCLIB", title: "摄影艺术", artist: "许嵩",
                          lyric: lyricsText, endTime: 267, duration: 267),
        LyricSearchResult(source: "网易云", title: "摄影艺术 (Live)", artist: "许嵩",
                          lyric: lyricsText, endTime: 252, duration: 252),
        LyricSearchResult(source: "QQ音乐", title: "摄影艺术", artist: "许嵩",
                          lyric: lyricsText, endTime: 241, duration: 241)
    ]
}

extension AppModel {

    func enterDemoMode() {
        isDemo = true
        let initialScreen = DemoSupport.screen
        if initialScreen == "welcome" || initialScreen == "login" || initialScreen == "welcomelocal" {
            if initialScreen == "welcomelocal" {
                // 欢迎页的「本地音乐 / 已下载（本机）」入口：种两条设备级已完成下载记录。
                let now = nowMillis()
                downloads = DemoSupport.downloadIndexes.map { idx in
                    let s = DemoSupport.songs[idx]
                    return DownloadRecord(songId: s.id, name: s.name, size: s.size, state: .done,
                                          received: s.size, updatedAt: now - 3_600_000, error: nil,
                                          fileName: sanitizeFileName(SongName.clean(s.name)))
                }
                refreshCacheStats()
            }
            authState = .loggedOut
            authNotice = ""
            if initialScreen == "login" { isShowingLogin = true }
            return
        }

        if let t = DemoSupport.themeArg {
            settings.theme = t == "light" ? .light : .dark
        } else {
            settings.theme = .dark
        }
        // 默认演示不启动在线调试服务（截图时不弹本地网络权限）；加 -uiDebugServer 才启动并做 HTTP 烟测。
        let startDebugServer = ProcessInfo.processInfo.arguments.contains("-uiDebugServer")
        if settings.debugServerEnabled != startDebugServer {
            settings.debugServerEnabled = startDebugServer
        }

        authState = .loggedIn
        accountKey = "demoAccount"
        accountLabel = "180****5606@189.cn"
        authNotice = ""
        AppPaths.ensureAccountDirs(accountKey)
        CoverStore.shared.configure(accountKey: accountKey)

        // 生成演示封面和占位歌词缓存（仅模拟器 demo 用）。
        let fm = AppPaths.fm
        let coverDir = AppPaths.coverDir(accountKey)
        let metaDir = AppPaths.metaDir(accountKey)
        try? fm.createDirectory(at: coverDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: metaDir, withIntermediateDirectories: true)
        deviceLyrics = DeviceLyricsState()
        for (idx, song) in DemoSupport.songs.enumerated() {
            let title = SongName.displayTitle(song, organize: true)
            let artist = SongName.displayArtist(song, organize: true)
            if let data = demoCover(title: title, artist: artist, index: idx).pngData() {
                try? data.write(to: coverDir.appendingPathComponent(AppPaths.safeFileStem(song.id) + ".img"), options: .atomic)
                try? AppPaths.fm.createDirectory(at: AppPaths.localCoversDir, withIntermediateDirectories: true)
                try? data.write(to: AppPaths.localCoversDir.appendingPathComponent(AppPaths.safeFileStem(song.id) + ".img"), options: .atomic)
            }
            try? DemoSupport.lyricsText.data(using: .utf8)?.write(to: metaDir.appendingPathComponent(AppPaths.safeFileStem(song.id) + ".lrc"), options: .atomic)
        }
        CoverStore.shared.clearMemory()

        let now = nowMillis()
        songs = DemoSupport.songs
        favorites = DemoSupport.favoriteIndexes.map { idx in
            let s = DemoSupport.songs[idx]
            return FavoriteItem(songId: s.id, name: s.name, size: s.size, addedAt: now - Int64(60_000 * (20 - idx)))
        }
        favoriteRemoved = []
        deletedEvents = DemoSupport.deletedIndexes.map { idx in
            let s = DemoSupport.songs[idx]
            return DeletedEvent(songId: s.id, name: s.name, size: s.size, deletedAt: now - 86_400_000)
        }
        recent = DemoSupport.recentIndexes.enumerated().map { offset, idx in
            let s = DemoSupport.songs[idx]
            return RecentItem(songId: s.id, name: s.name, size: s.size, at: now - Int64(offset) * 600_000)
        }
        chosenLyrics = [:]
        lyricOffsets = [DemoSupport.songs[0].id: OffsetRecord(id: DemoSupport.songs[0].id, offset: 0, updatedAt: now)]
        persistedSync = SyncPersistedState(owner: accountKey, dirty: false, syncedOnce: true,
                                           lastFile: "云盘音乐收藏名单-20261220-102800-320.json",
                                           lastSyncAt: now, lastError: "", changedAt: now)
        playMode = .order
        isScanning = false
        scanFailed = false
        scanFound = songs.count
        scanMessage = "扫描完成，共 \(songs.count) 首"

        // 演示下载：在「文件」App 目录里放两个占位文件，让下载统计可信。
        var demoDownloads: [DownloadRecord] = []
        for idx in DemoSupport.downloadIndexes {
            let s = DemoSupport.songs[idx]
            let name = sanitizeFileName(SongName.clean(s.name))
            let url = AppPaths.downloadsDir.appendingPathComponent(name)
            try? fm.createDirectory(at: AppPaths.downloadsDir, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: url.path) {
                fm.createFile(atPath: url.path, contents: Data(count: Int(s.size)))
            }
            demoDownloads.append(DownloadRecord(songId: s.id, name: s.name, size: s.size, state: .done,
                                                received: s.size, updatedAt: now - 3_600_000, error: nil,
                                                fileName: name))
        }
        downloads = demoDownloads

        rebuildDisplay()
        refreshCacheStats()

        let screen = DemoSupport.screen
        switch screen {
        case "favorites":
            libraryTab = .favorites
            rebuildDisplay()
        case "mainplaying":
            // 我喜欢的 + 底部播放条（验证 2.1.0：收藏按 addedAt 新→旧；底栏碟片 / 扫光 / 圆钮）。
            libraryTab = .favorites
            rebuildDisplay()
            let song = DemoSupport.songs[12]
            currentSong = song
            queue = plan.favorites
            queueIndex = queue.firstIndex(where: { $0.id == song.id }) ?? 0
            lyrics = LyricsLogic.parse(DemoSupport.lyricsText)
            duration = 267
            progress = 78
            lyricOffsetMs = 0
            currentLine = -1
            updateCurrentLine(force: true)
            currentCover = CoverStore.shared.cached(song)
            currentCoverTint = currentCover?.dominantTint ?? C.defaultTint
            isPlaying = true
            isPreparing = false
            isPlayerPresented = false
            isLyricsPage = false
            locateCurrentIfPossible()
        case "scanning":
            // 模拟「边扫边出」：当前只扫到 9 首，其余还在扫描队列中。
            songs = Array(DemoSupport.songs.prefix(9))
            isScanning = true
            scanFailed = false
            scanFolders = 37
            scanPages = 5
            scanFound = songs.count
            scanMessage = "正在扫描… 已发现 \(songs.count) 首"
            rebuildDisplay()
        case "recent":
            page = .recent
            rebuildDisplay()
        case "downloaded":
            page = .downloaded
            rebuildDisplay()
        case "localmusic":
            // 本地音乐 = 云盘下载 + 本机导入 + 设备歌词（设备级）；「已下载」= 下载管理 / 文件。
            let ts = nowMillis()
            for idx in DemoSupport.downloadIndexes {
                let s = DemoSupport.songs[idx]
                deviceLyrics.chosen[s.id] = LyricRecord(id: s.id, text: DemoSupport.lyricsText, updatedAt: ts)
                writeLyricSidecar(for: s, text: DemoSupport.lyricsText)
            }
            // 演示两条本机导入音频（Documents/本地音乐 + 设备歌词；一条已配词、一条待配词）。
            let importedSeeds: [(name: String, bytes: Int)] = [
                ("夏日晚风.flac", 6_291_456),
                ("周深 - 大鱼.mp3", 4_521_000)
            ]
            try? fm.createDirectory(at: AppPaths.localMusicDir, withIntermediateDirectories: true)
            for seed in importedSeeds {
                let url = AppPaths.localMusicDir.appendingPathComponent(seed.name)
                if !fm.fileExists(atPath: url.path) {
                    fm.createFile(atPath: url.path, contents: Data(count: seed.bytes))
                }
            }
            refreshLocalMusic()
            if let first = localSongs.first {
                deviceLyrics.chosen[first.id] = LyricRecord(id: first.id, text: DemoSupport.lyricsText, updatedAt: ts)
                writeLyricSidecar(for: first, text: DemoSupport.lyricsText)
            }
            saveDeviceLyrics()
            page = .localMusic
            rebuildDisplay()
            let song = DemoSupport.songs[1]
            currentSong = song
            queue = downloadedDoneSongs() + localSongs
            queueIndex = queue.firstIndex(where: { $0.id == song.id }) ?? 0
            lyrics = LyricsLogic.parse(DemoSupport.lyricsText)
            duration = 267
            progress = 78
            lyricOffsetMs = 0
            currentLine = -1
            updateCurrentLine(force: true)
            currentCover = CoverStore.shared.cached(song)
            currentCoverTint = currentCover?.dominantTint ?? C.defaultTint
            isPlaying = true
            isPreparing = false
            isPlayerPresented = false
            isLyricsPage = false
            locateCurrentIfPossible()
        case "lyricsearch":
            // 2.2.1：Android 式歌词搜索大卡片（实时高亮当前播放行）——固定演示结果，不联网。
            let song = DemoSupport.songs[0]
            currentSong = song
            queue = plan.local
            queueIndex = queue.firstIndex(where: { $0.id == song.id }) ?? 0
            lyrics = LyricsLogic.parse(DemoSupport.lyricsText)
            duration = 267
            progress = 78
            lyricOffsetMs = 0
            currentLine = -1
            updateCurrentLine(force: true)
            currentCover = CoverStore.shared.cached(song)
            currentCoverTint = currentCover?.dominantTint ?? C.defaultTint
            isPlaying = true
            isPreparing = false
            isPlayerPresented = false
            isLyricsPage = false
            lyricSearchSong = song
            isShowingLyricSearch = true
            locateCurrentIfPossible()
        case "deleted":
            page = .deleted
            rebuildDisplay()
        case "onlinesearch":
            // 2.3.0：LX 在线搜索 sheet（空状态；真实网络搜索通过 /action/lx-search 验证）。
            onlineSheet = .search
        case "onlinesources":
            // 2.3.0：LX 用户源管理 sheet（17 个一次性导入的用户配置）。
            onlineSheet = .sources
        case "settings":
            page = .settings
        case "drawer":
            isDrawerOpen = true
        case "support":
            isShowingSupport = true
        case "search":
            searchText = "许嵩"
        case "player", "lyrics":
            let song = DemoSupport.songs[0]
            currentSong = song
            queue = plan.local
            queueIndex = queue.firstIndex(where: { $0.id == song.id }) ?? 0
            lyrics = LyricsLogic.parse(DemoSupport.lyricsText)
            duration = 267
            progress = 78
            lyricOffsetMs = 0
            currentLine = -1
            updateCurrentLine(force: true)
            currentCover = CoverStore.shared.cached(song)
            currentCoverTint = currentCover?.dominantTint ?? C.defaultTint
            isPlaying = true
            isPreparing = false
            isPlayerPresented = true
            isLyricsPage = screen == "lyrics"
        case "lightplayer":
            settings.theme = .light
            let song = DemoSupport.songs[0]
            currentSong = song
            queue = plan.local
            queueIndex = queue.firstIndex(where: { $0.id == song.id }) ?? 0
            lyrics = LyricsLogic.parse(DemoSupport.lyricsText)
            duration = 267
            progress = 78
            lyricOffsetMs = 0
            currentLine = -1
            updateCurrentLine(force: true)
            currentCover = CoverStore.shared.cached(song)
            currentCoverTint = currentCover?.dominantTint ?? C.defaultTint
            isPlaying = true
            isPreparing = false
            isPlayerPresented = true
            isLyricsPage = false
        default:
            break
        }

        if ProcessInfo.processInfo.arguments.contains("-uiDebugServer") {
            DebugServer.shared.start()
        }
    }

    private func demoCover(title: String, artist: String, index: Int) -> UIImage {
        let size = CGSize(width: 600, height: 600)
        let pal = DemoSupport.palettes[index % DemoSupport.palettes.count]
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let colors = pal.map { UIColor(hex: $0).cgColor } as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: colors, locations: [0, 0.52, 1]) {
                cg.drawLinearGradient(gradient, start: .zero,
                                      end: CGPoint(x: 600, y: 600), options: [])
            }
            cg.setFillColor(UIColor.white.withAlphaComponent(0.065).cgColor)
            cg.fillEllipse(in: CGRect(x: -120, y: 300, width: 560, height: 560))
            cg.setFillColor(UIColor.black.withAlphaComponent(0.16).cgColor)
            cg.fillEllipse(in: CGRect(x: 250, y: -160, width: 560, height: 560))
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.16).cgColor)
            cg.setLineWidth(2)
            cg.strokeEllipse(in: CGRect(x: 350, y: 58, width: 190, height: 190))
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.09).cgColor)
            cg.strokeEllipse(in: CGRect(x: 374, y: 82, width: 142, height: 142))
            if let symbol = UIImage(systemName: "music.note",
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 110, weight: .semibold))?
                .withTintColor(UIColor.white.withAlphaComponent(0.86), renderingMode: .alwaysOriginal) {
                symbol.draw(in: CGRect(x: 414, y: 92, width: 82, height: 112))
            }
            let para = NSMutableParagraphStyle()
            para.lineBreakMode = .byTruncatingTail
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 46, weight: .bold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.95),
                .paragraphStyle: para
            ]
            (title as NSString).draw(in: CGRect(x: 38, y: 468, width: 524, height: 58),
                                     withAttributes: titleAttrs)
            let artistAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 26, weight: .medium),
                .foregroundColor: UIColor.white.withAlphaComponent(0.72),
                .paragraphStyle: para
            ]
            (artist as NSString).draw(in: CGRect(x: 40, y: 530, width: 520, height: 36),
                                      withAttributes: artistAttrs)
        }
    }
}

private extension DemoSupport {
    static let likes = Set(favoriteIndexes)
}
