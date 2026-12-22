import Foundation
import SwiftUI
import AVFoundation
import MediaPlayer
import UIKit

enum AuthState {
    case checking
    case loggedOut
    case loggedIn
}

enum AppPage: Hashable {
    case library          // 云盘音乐（账号云盘扫描曲库）
    case recent           // 最近播放（设备级）
    case localMusic       // 本地音乐（本机导入音频，设备级）
    case downloaded       // 已下载（云盘手动下载，设备级）
    case deleted          // 已删除（账号级）
    case settings
}

enum LibraryTab: Hashable {
    case local
    case favorites
}

struct ExportedFile: Identifiable {
    let id = UUID()
    let url: URL
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    static let appVersion = "2.3.10"
    static let appBuild = "55"

    // MARK: Auth
    @Published var authState: AuthState = .checking
    @Published var accountKey: String = ""
    @Published var accountLabel: String = ""
    @Published var authNotice: String = ""
    @Published var isShowingLogin = false

    // MARK: Settings & UI
    @Published var settings = AppSettings() {
        didSet {
            if settings != oldValue { settingsChanged(from: oldValue) }
        }
    }
    @Published var page: AppPage = .library
    @Published var libraryTab: LibraryTab = .local
    @Published var searchText: String = "" {
        // 2.3.6：搜索只重新过滤预建好的 base 列表，不再 buildPlan / 收藏匹配 / 扫描整理。
        // 设置页不显示列表：清搜索词不触发过滤（改为标记 dirty，返回时按需重建）。
        didSet { if oldValue != searchText, page != .settings { applySearchFilter() } }
    }
    @Published var isDrawerOpen = false
    @Published var isPlayerPresented = false
    @Published var isLyricsPage = false
    @Published var toast: ToastMessage?
    @Published var isShowingLyricSearch = false
    @Published var lyricSearchSong: Song?
    @Published var exportedFile: ExportedFile?

    // 设备级资料（不跟账号走；退出/换号仍保留）
    @Published var localSongs: [Song] = []      // Documents/本地音乐 里的本机导入音频
    @Published var deviceLyrics = DeviceLyricsState()
    @Published var isLocalOnlyMode = false
    var localMusicFiles: [String: URL] = [:]

    // MARK: Library
    @Published var songs: [Song] = []
    @Published var isScanning = false
    @Published var scanPages = 0
    @Published var scanFound = 0
    @Published var scanFolders = 0
    @Published var scanMessage = ""
    @Published var scanFailed = false
    @Published var plan = LibraryPlan()
    @Published var favoriteSongIds = Set<String>()
    @Published var visibleSongs: [Song] = []
    @Published var visibleTotal = 0
    @Published var visibleSubtitle = ""
    /// 2.3.2：对齐 Android ViewPager2 —— 两个 tab 的列表都预先算好，左右滑只做原生翻页 / 轻量换引用，不再在滑完时 rebuildDisplay。
    @Published var libraryLocalSongs: [Song] = []
    @Published var libraryFavoriteSongs: [Song] = []
    @Published var libraryLocalTotal = 0
    @Published var libraryFavoriteTotal = 0
    @Published var libraryLocalSubtitle = ""
    @Published var libraryFavoriteSubtitle = ""
    /// 未过滤的 base 列表（搜索只过滤这些；输入法 / 搜索切换不再重建 plan）。
    var libraryLocalBase: [Song] = []
    var libraryFavoriteBase: [Song] = []
    var libraryLocalBaseSubtitle = ""
    var libraryFavoriteBaseSubtitle = ""
    var displayBaseSongs: [Song] = []
    var displayBaseSubtitle = ""
    /// 2.3.9：预计算搜索索引（小写 title\nartist\nrawName），只在第一次搜索/提交时建一次；搜索提交只做 contains。
    var libraryLocalSearchKeys: [String]?
    var libraryFavoriteSearchKeys: [String]?
    var displaySearchKeys: [String]?
    /// 2.3.9：搜索输入框正在编辑（键盘/输入法组合中）。编辑期间不发布 progress，避免 1Hz 整页重算打断输入。
    var isSearchEditing = false
    /// 在设置页期间是否有影响列表的改动（排序/合并/收藏/删除/搜索词等）；没有则从设置返回可复用缓存，不 rebuildDisplay。
    var displayDirtyWhileSettings = false
    /// 2.3.4：页面切换过渡方向（前进从右进 / 返回从左进）与轻量方向过渡。
    var pageTransitionPush = true
    /// 用户正在拖动 / 滚动 / 滑动时临时抑制 progress 发布，避免与原生分页 / 滚动抢重算。
    var interactionSuppressUntil: TimeInterval = 0
    @Published var locateTick = 0
    @Published var locateTargetId: String?

    // MARK: Favorites / sync
    @Published var favorites: [FavoriteItem] = []
    @Published var favoriteRemoved: [FavoriteTombstone] = []
    @Published var deletedEvents: [DeletedEvent] = []
    @Published var chosenLyrics: [String: LyricRecord] = [:]
    @Published var lyricOffsets: [String: OffsetRecord] = [:]
    @Published var persistedSync = SyncPersistedState()
    @Published var syncInProgress = false

    // MARK: Recent
    @Published var recent: [RecentItem] = []

    // MARK: Downloads / cache
    @Published var downloads: [DownloadRecord] = []
    @Published var cacheStats = CacheStats()
    @Published var cacheRevision = 0

    // MARK: Player
    @Published var currentSong: Song?
    @Published var isPlaying = false
    @Published var isPreparing = false
    @Published var progress: Double = 0
    @Published var duration: Double = 0
    @Published var playMode: PlayMode = .order
    @Published var queue: [Song] = []
    @Published var queueIndex = 0
    @Published var lyrics: [LyricLine] = []
    @Published var lyricsLoading = false
    @Published var lyricsMessage = ""
    @Published var currentLine = -1
    @Published var currentCover: UIImage?
    @Published var currentCoverTint: Color = Color(hex: 0x2B5BFF)
    @Published var playbackError: String?
    @Published var lyricOffsetMs = 0

    // MARK: Online music sources (user-configured LX scripts; defaults empty)
    @Published var onlineSources = OnlineSourcesConfig.empty
    @Published var onlineSheet: OnlineSheet?
    /// 当前“在线试听”歌曲的直链 / 播放头（只在内存；不写云盘库 / 本地音乐 / 最近播放）。
    var onlineStreamURLs: [String: URL] = [:]
    var onlineStreamHeaders: [String: [String: String]] = [:]
    /// DebugServer 的 LX 搜索 / 试听联动缓存（仅内存，便于 Actions 实测）。
    var onlineDebugTracks: [OnlineSearchTrack] = []
    /// 在线搜索状态保留（关掉 sheet / 试听返回后仍显示上次关键词与结果；90s 内同关键词直接复用）。
    var onlineLastSearchQuery = ""
    var onlineLastSearchOutcome: OnlineSearchOutcome?
    var onlineLastSearchAt: TimeInterval = 0

    // MARK: Internal runtime state
    var didBootstrap = false
    var isDemo = false
    var restoredAccountKey = ""
    var toastTask: Task<Void, Never>?
    var scanTask: Task<Void, Never>?
    var scanGeneration = 0
    /// 边扫边出期间用于失败恢复的旧曲库快照。
    var scanBackupSongs: [Song]?
    var syncDebounceTask: Task<Void, Never>?
    var syncRetryTask: Task<Void, Never>?
    var periodicSyncTask: Task<Void, Never>?
    // B：云端文件树 canonical → 前台轻量 list `/云盘音乐` 合并（不新增共享字段、不做删除）。
    var cloudFolderRefreshTimerTask: Task<Void, Never>?
    var cloudFolderRefreshTask: Task<Void, Never>?
    var cloudFolderRefreshRunning = false
    var cloudFolderRefreshLastAt: TimeInterval = 0
    var cloudFolderRefreshLastReason = ""
    var cloudFolderRefreshLastAdded = 0
    var cloudFolderRefreshLastUpdated = 0
    var cloudFolderRefreshLastFiles = 0
    var cloudRefreshFolderId: String?
    var cloudRefreshFolderAccount: String?
    var appIsActive = true
    var syncRetryCount = 0
    var syncGeneration = 0
    var syncIsRunning = false
    var syncAgain = false
    /// 当前这轮 sync 开始时的 persistedSync.changedAt；用于合并 sync 期间的重复触发（只有本地数据真的变了才排下一轮）。
    var syncStartedChangedAt: Int64 = 0
    /// 2.3.8：上一轮 sync 耗时 / 触发方式（仅诊断展示，不参与同步数据）。
    var syncLastTookMs: Int = 0
    var syncLastTrigger: String = ""

    var player: AVPlayer?
    var playerItem: AVPlayerItem?
    var timeObserver: Any?
    var itemStatusObservation: NSKeyValueObservation?
    var endObserver: NSObjectProtocol?
    var failObserver: NSObjectProtocol?
    var streamLoader: StreamLoader?
    var loadGeneration = 0
    var currentStreamURL: URL?
    var pendingResumePosition: Double?
    var playbackSnapshot = PlaybackSnapshot()
    var playbackSaveCounter = 0
    /// 非播放页降频发布 progress（0.5s / 设置页 0.75s），避免每次 tick 让 671 首列表 / 整页设置一起重算。
    var lastProgressPublishAt: TimeInterval = 0
    /// 缓存统计后台枚举任务（不在主线程扫描 cover / meta / audio 目录）。
    var cacheStatsTask: Task<Void, Never>?
    var streamRetryCount = 0
    var prefetchedURLs: [String: (url: URL, at: Date)] = [:]
    var preloadTask: Task<Void, Never>?
    var shuffleHistory: [Int] = []
    var startSeekPending = false
    var wasInterruptedWhilePlaying = false
    var systemObservers: [NSObjectProtocol] = []

    var manualDownloaders: [String: AudioDownloader] = [:]
    var cacheDownloaders: [String: AudioDownloader] = [:]
    var downloadTokens: [String: Int] = [:]
    var cacheTokens: [String: Int] = [:]

    var lyricLoadGeneration = 0
    var hasSetupObservers = false

    private init() {
        AppPaths.ensureDirectories()
        if let s = StoreIO.load(AppSettings.self, from: AppPaths.settings) {
            settings = s
        }
        DiagLog.enabled = settings.diagEnabled
        onlineSources = OnlineSourcesStore.load()

        // 云盘曲库现在按账号存（accounts/<key>/library.json），在 applyAccountIdentity 里加载。
        if let list = StoreIO.load([RecentItem].self, from: AppPaths.recent) { recent = list }
        if let dl = StoreIO.load(DeviceLyricsState.self, from: AppPaths.localLyrics) { deviceLyrics = dl }
        refreshLocalMusic()
        if let list = StoreIO.load([DownloadRecord].self, from: AppPaths.downloads) {
            downloads = list.map { rec in
                var r = rec
                if r.state == .downloading || r.state == .queued { r.state = .paused }
                return r
            }
        }
        if let saved = StoreIO.load(PersistedFavorites.self, from: AppPaths.favorites) {
            favorites = saved.favorites
            favoriteRemoved = saved.favoriteRemoved
        }
        if let saved = StoreIO.load(PersistedDeleted.self, from: AppPaths.deleted) {
            deletedEvents = saved.events
        }
        if let saved = StoreIO.load(SyncPersistedState.self, from: AppPaths.sync) {
            persistedSync = saved
        }
        if let saved = StoreIO.load(PersistedAccount.self, from: AppPaths.account) {
            accountKey = saved.key
            accountLabel = saved.label
        }
        if let saved = StoreIO.load(PlaybackSnapshot.self, from: AppPaths.playback) {
            playbackSnapshot = saved
            playMode = PlayMode(rawValue: saved.mode) ?? .order
        }
        CloudClient.shared.cookieProvider = { SessionStore.shared.cookieHeader() }
        if !accountKey.isEmpty {
            CoverStore.shared.configure(accountKey: accountKey)
        }
        rebuildDisplay()
        refreshCacheStats()
    }

    // MARK: - Bootstrap / auth

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        if DemoSupport.isDemo {
            enterDemoMode()
            return
        }
        setupSystemObservers()
        startPeriodicSyncTimer()
        startCloudFolderRefreshTimer()
        // 在线调试服务：默认开启；登录态失效时也能用（方便排查登录）。
        syncDebugServer()

        if SessionStore.shared.cookies.isEmpty {
            authState = .loggedOut
            return
        }
        authState = .checking
        do {
            let brief = try await CloudClient.shared.getBriefInfo()
            await activateAccount(brief: brief, isNewLogin: false)
        } catch let e as CloudError where e.isSessionExpired {
            SessionStore.shared.clear()
            authState = .loggedOut
            authNotice = "登录状态已失效，请重新登录"
            DiagLog.log("auth", "session expired at bootstrap")
        } catch {
            if let stored = StoreIO.load(PersistedAccount.self, from: AppPaths.account), !stored.key.isEmpty {
                accountKey = stored.key
                accountLabel = stored.label
                activateOffline(key: stored.key, label: stored.label)
                authNotice = "网络不可用，已离线显示"
                DiagLog.log("auth", "offline fallback: \(error.localizedDescription)")
            } else {
                authState = .loggedOut
                authNotice = "无法连接天翼云盘：\(error.localizedDescription)"
            }
        }
    }

    private func applyAccountIdentity(key: String, label: String) {
        let previousKey = accountKey
        accountKey = key
        accountLabel = label
        StoreIO.save(PersistedAccount(key: key, label: label), to: AppPaths.account)
        AppPaths.ensureAccountDirs(key)
        CoverStore.shared.configure(accountKey: key)
        loadAccountCaches(key)

        let savedFav = StoreIO.load(PersistedFavorites.self, from: AppPaths.favorites)
        if let savedFav, savedFav.owner == key {
            favorites = savedFav.favorites
            favoriteRemoved = savedFav.favoriteRemoved
        } else {
            favorites = []
            favoriteRemoved = []
        }
        let savedDel = StoreIO.load(PersistedDeleted.self, from: AppPaths.deleted)
        if let savedDel, savedDel.owner == key {
            deletedEvents = savedDel.events
        } else {
            deletedEvents = []
        }
        if persistedSync.owner != key {
            persistedSync = SyncPersistedState(owner: key)
        }
        // 云盘曲库跟账号走：accounts/<key>/library.json；旧版全局 library 首次迁移给当前账号。
        AppPaths.migrateLegacyLibraryIfNeeded(key, previousKey: previousKey)
        songs = StoreIO.load([Song].self, from: AppPaths.libraryFile(key)) ?? []
        migrateAllDownloadedLyricsToDeviceIfNeeded()
        authState = .loggedIn
        authNotice = ""
        rebuildDisplay()
        restorePlaybackIfNeeded()
        trimAudioCache()
        refreshCacheStats()
    }

    private func activateOffline(key: String, label: String) {
        applyAccountIdentity(key: key, label: label)
        locateCurrentIfPossible()
        showToast("网络不可用，已离线显示本地曲库")
    }

    func activateAccount(brief: CloudBriefInfo, isNewLogin: Bool) async {
        let label = brief.userAccount.isEmpty ? brief.nickname : brief.userAccount
        applyAccountIdentity(key: brief.encryptAccount, label: label)
        startCloudFolderRefreshTimer()
        scheduleCloudFolderRefresh(reason: "account", force: true)
        DiagLog.log("auth", "account active key=\(brief.encryptAccount.prefix(8))… label=\(label) new=\(isNewLogin)")

        if songs.isEmpty {
            // 后台扫描，让登录页 / 启动页立即切到曲库并显示扫描进度。
            Task { @MainActor [weak self] in
                await self?.scan()
            }
        } else {
            // 2.3.10：applyAccountIdentity 刚 rebuild 过（且 restorePlayback 不再二次 rebuild），这里不再重复 1.3s 构建。
            locateCurrentIfPossible()
            // 2.3.8：启动时若上次同步很近（<30s）且无本地改动，不再重复一次全量 sync；
            // 回前台/定时仍会按需补查（文件未变时只一次根目录 list）。
            if needsForegroundSyncCheck(threshold: 30) || persistedSync.dirty {
                DiagLog.log("sync", "startup trigger lastSyncAt=\(persistedSync.lastSyncAt) dirty=\(persistedSync.dirty)")
                scheduleSync(delay: 0.25)
            } else {
                DiagLog.log("sync", "startup sync skipped (recent) lastSyncAt=\(persistedSync.lastSyncAt)")
            }
        }
    }

    /// 登录网页里点完登录后调用：抓 Cookie → 校验账号 → 激活。
    func completeLoginFromWeb() async -> (ok: Bool, message: String) {
        let cookies = await SessionStore.shared.captureFromWeb()
        guard !cookies.isEmpty else {
            return (false, "还没有读取到登录会话，请确认已登录并看到云盘页面")
        }
        do {
            let brief = try await CloudClient.shared.getBriefInfo()
            await activateAccount(brief: brief, isNewLogin: true)
            isShowingLogin = false
            showToast("登录成功，欢迎使用云盘音乐")
            return (true, "")
        } catch {
            // 清掉刚抓到但验证失败的 Cookie，方便用户重试
            SessionStore.shared.clear()
            return (false, "登录会话无效：\(error.localizedDescription)")
        }
    }

    func logout() {
        DiagLog.log("auth", "logout")
        scanGeneration &+= 1
        scanBackupSongs = nil
        syncGeneration += 1
        syncDebounceTask?.cancel()
        syncRetryTask?.cancel()
        syncIsRunning = false
        syncInProgress = false
        pauseAllDownloadersForLogout()
        stopPlayback(clearCurrent: true)
        SessionStore.shared.clear()
        persistedSync = SyncPersistedState()
        StoreIO.save(PersistedFavorites(owner: "", favorites: [], favoriteRemoved: []), to: AppPaths.favorites)
        StoreIO.save(PersistedDeleted(owner: "", events: []), to: AppPaths.deleted)
        StoreIO.save(persistedSync, to: AppPaths.sync)
        favorites = []
        favoriteRemoved = []
        deletedEvents = []
        chosenLyrics = [:]
        lyricOffsets = [:]
        songs = []
        plan = LibraryPlan()
        visibleSongs = []
        visibleTotal = 0
        visibleSubtitle = ""
        favoriteSongIds = []
        isScanning = false
        scanTask?.cancel()
        // 云盘曲库文件保留在 accounts/<key>/library.json（跟账号走，重新登录同账号可复用）；只清内存。
        try? AppPaths.fm.removeItem(at: AppPaths.playback)
        playbackSnapshot = PlaybackSnapshot()
        restoredAccountKey = ""
        accountKey = ""
        accountLabel = ""
        authState = .loggedOut
        authNotice = ""
        isLocalOnlyMode = false
        page = .library
        libraryTab = .local
        searchText = ""
        isDrawerOpen = false
        isPlayerPresented = false
        isLyricsPage = false
        exportedFile = nil
        rebuildDisplay()
    }

    func handleSessionExpired() {
        guard authState == .loggedIn || authState == .checking else { return }
        DiagLog.log("auth", "session expired")
        // 扫描中途登录态失效：中止本次扫描并恢复旧曲库，避免半截列表留在内存里。
        if isScanning || scanBackupSongs != nil {
            scanGeneration &+= 1
            if let backup = scanBackupSongs {
                songs = backup
                rebuildDisplay()
            }
            scanBackupSongs = nil
            isScanning = false
            scanFailed = true
            scanFound = songs.count
            scanMessage = "登录状态已失效，已恢复原曲库；重新登录后可再扫描"
        }
        syncGeneration += 1
        syncDebounceTask?.cancel()
        syncRetryTask?.cancel()
        syncIsRunning = false
        syncInProgress = false
        SessionStore.shared.clear()
        if isPlaying { pause() }
        authState = .loggedOut
        authNotice = "登录状态已失效，请重新登录"
        isDrawerOpen = false
        isPlayerPresented = false
        isLyricsPage = false
        showToast("登录状态已失效，请重新登录", isError: true)
    }

    // MARK: - Settings

    private func settingsChanged(from old: AppSettings) {
        DiagLog.enabled = settings.diagEnabled
        StoreIO.save(settings, to: AppPaths.settings)
        if old.autoOrganize != settings.autoOrganize
            || old.mergeSameName != settings.mergeSameName
            || old.sortMode != settings.sortMode {
            rebuildDisplay()
        }
        if old.cacheLimitMB != settings.cacheLimitMB {
            trimAudioCache()
            refreshCacheStats()
        }
        if old.debugServerEnabled != settings.debugServerEnabled {
            syncDebugServer()
        }
    }

    /// 按设置启停局域网在线调试 HTTP 服务（端口 8899）。
    func syncDebugServer() {
        if settings.debugServerEnabled {
            DebugServer.shared.start()
        } else {
            DebugServer.shared.stop()
        }
    }

    func saveSettings() {
        StoreIO.save(settings, to: AppPaths.settings)
    }

    // MARK: - Navigation / UI helpers

    private func pageDepth(_ p: AppPage) -> Int {
        switch p {
        case .library: return 0
        case .settings: return 2
        default: return 1
        }
    }

    /// 页面切换轻量过渡：前进（云盘→子页/设置）从右淡入、旧页向左淡出；返回反之。
    /// 只动 opacity + 18pt offset（不参与布局、不做整份列表的 spring 几何动画），避免 2.3.1 那种重建式卡顿。
    var pageTransition: AnyTransition {
        let push = pageTransitionPush
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: push ? 18 : -18)),
            removal: .opacity.combined(with: .offset(x: push ? -12 : 12))
        )
    }

    /// 拖动 / 滚动 / 左右翻页期间临时不发布 progress（不是 @Published，不触发视图重算；50ms 后自动失效）。
    func noteUserDragging() {
        interactionSuppressUntil = Date().timeIntervalSince1970 + 0.35
    }

    func noteUserDragEnded() {
        interactionSuppressUntil = Date().timeIntervalSince1970 + 0.65
    }

    func selectPage(_ target: AppPage, tab: LibraryTab? = nil) {
        isSearchEditing = false
        if target == .localMusic { refreshLocalMusic() }
        if let tab { libraryTab = tab }
        if target == .library, let tab { libraryTab = tab }
        pageTransitionPush = pageDepth(target) >= pageDepth(page)
        if isDrawerOpen {
            // 抽屉自身 0.18s 滑出（只动画抽屉），新页面同时轻量淡入；不再把大列表卷进同一布局动画。
            withAnimation(.easeInOut(duration: 0.18)) { isDrawerOpen = false }
        }
        let wasSettings = page == .settings
        if target == .settings {
            page = target
            // 设置页不清空搜索也会在离开时复用旧列表；若搜索词非空必须清掉并标记 dirty。
            if !searchText.isEmpty {
                searchText = ""
                displayDirtyWhileSettings = true
            }
            return
        }
        page = target
        searchText = ""
        if wasSettings, target == .library, !displayDirtyWhileSettings {
            // 2.3.3：设置页没改显示相关数据 → 直接用进设置前预建的 plan / 双页缓存返回，
            // 不再跑 buildPlan + 收藏匹配 + 全量过滤（这就是点左上返回 “很卡” 的主因）。
            applyLibraryTabSelection()
            locateCurrentIfPossible()
        } else {
            displayDirtyWhileSettings = false
            rebuildDisplay()
            locateCurrentIfPossible()
        }
        // B：打开云盘音乐（首页 / 从设置等返回）时轻量刷新 /云盘音乐。
        if target == .library { scheduleCloudFolderRefresh(reason: "open") }
    }

    func setLibraryTab(_ tab: LibraryTab) {
        guard libraryTab != tab else { return }
        let wasLibrary = page == .library
        libraryTab = tab
        page = .library
        if wasLibrary {
            // 2.3.2：两个 tab 的列表已预建 —— 只换 visible 引用（无 buildPlan / 无 rebuild）。
            applyLibraryTabSelection()
        } else {
            rebuildDisplay()
        }
        locateCurrentIfPossible()
        scheduleCloudFolderRefresh(reason: "tab")
    }

    /// 预建双页后，切 tab 只更新当前 visible（playSong 队列 / /songs / 状态条仍读 visibleSongs）。
    func applyLibraryTabSelection() {
        guard page == .library else { return }
        if libraryTab == .local {
            visibleSongs = libraryLocalSongs
            visibleTotal = libraryLocalTotal
            visibleSubtitle = libraryLocalSubtitle
        } else {
            visibleSongs = libraryFavoriteSongs
            visibleTotal = libraryFavoriteTotal
            visibleSubtitle = libraryFavoriteSubtitle
        }
    }

    // MARK: - Search indexing / editing (2.3.9)

    /// 预计算搜索串：歌名 / 歌手 / raw 文件名，小写一次；提交搜索时只做 contains。
    private func searchHaystack(_ song: Song) -> String {
        (displayTitle(song) + "\n" + displayArtist(song) + "\n" + song.name).lowercased()
    }

    private func filterByKeys(_ base: [Song], keys: [String], q: String) -> [Song] {
        guard !q.isEmpty else { return base }
        guard keys.count == base.count else {
            // 索引异常兜底（正常不会走到）
            return base.filter { searchHaystack($0).contains(q) }
        }
        var out: [Song] = []
        out.reserveCapacity(base.count)
        for i in base.indices where keys[i].contains(q) {
            out.append(base[i])
        }
        return out
    }

    /// 2.3.9：输入框提交（键盘“搜索”/“搜索”按钮/清空/失焦）才真正改搜索词。
    /// 打字期间只改 LibrarySearchBar 的局部 draft，不碰 model / 列表 / SwiftUI 树。
    func applySearchText(_ value: String) {
        let t0 = Date()
        if searchText != value {
            searchText = value
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            DiagLog.log("search", "apply q=\(value) results=\(visibleSongs.count) took=\(ms)ms")
        }
    }

    /// 搜索输入框焦点变化：编辑期间暂停 1Hz progress 发布（键盘弹出时不再整页重算）；
    /// 退后台 appIsActive=false / 打开播放器时仍照常更新锁屏与进度。
    func setSearchEditing(_ editing: Bool) {
        if isSearchEditing != editing {
            isSearchEditing = editing
            DiagLog.log("search", editing ? "edit begin" : "edit end")
        }
    }

    func openLibraryTabFromDrawer(_ tab: LibraryTab) {
        selectPage(.library, tab: tab)
    }

    // 抽屉动画只包住抽屉自身（不再用 LoggedInRoot 的 .animation(value: isDrawerOpen)）：
    // 之前从抽屉点设置时，抽屉关闭与整页 LibraryPage→SettingsView 切换在同一个 spring 事务里，
    // 1140 行列表被隐式动画参与布局 → 打开设置明显卡一下。现在设置页即时切换、不做大列表过渡动画。
    func openDrawer() {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { isDrawerOpen = true }
    }
    func closeDrawer() {
        withAnimation(.easeInOut(duration: 0.2)) { isDrawerOpen = false }
    }

    func openPlayer() {
        guard currentSong != nil else { return }
        isLyricsPage = false
        isPlayerPresented = true
    }

    func dismissPlayer() {
        isPlayerPresented = false
        isLyricsPage = false
        if page == .recent { rebuildDisplay() }
        locateCurrentIfPossible()
        // 2.3.8：关播放页不再触发同步（回前台/每 2 分钟/修改后已经覆盖；避免“关播放器就卡一下”）。
    }

    func openLyricSearch(for song: Song? = nil) {
        lyricSearchSong = song ?? currentSong
        isShowingLyricSearch = true
    }

    func showToast(_ text: String, isError: Bool = false) {
        toastTask?.cancel()
        let message = ToastMessage(text: text, isError: isError)
        toast = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: isError ? 3_500_000_000 : 2_400_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.toast?.id == message.id { self.toast = nil }
        }
    }

    func clearToast() { toast = nil }

    // MARK: - Derived display helpers

    func displayTitle(_ song: Song) -> String {
        SongName.displayTitle(song, organize: settings.autoOrganize)
    }

    func displayArtist(_ song: Song) -> String {
        SongName.displayArtist(song, organize: settings.autoOrganize)
    }

    func isFavorite(_ song: Song) -> Bool {
        favoriteSongIds.contains(song.id)
    }

    func isDeleted(_ song: Song) -> Bool {
        SyncLogic.isSongDeleted(song, events: deletedEvents)
    }

    func isCurrent(_ song: Song) -> Bool {
        guard let cur = currentSong else { return false }
        if song.id == cur.id { return true }
        if let rep = plan.localRepByRawId[cur.id], rep == song.id { return true }
        return false
    }

    func downloadRecord(for songId: String) -> DownloadRecord? {
        downloads.first { $0.songId == songId }
    }

    func isDownloaded(_ song: Song) -> Bool {
        downloadRecord(for: song.id)?.state == .done
    }

    var libraryCount: Int { plan.local.count }
    var displayedFavoriteCount: Int { plan.favorites.count }
    var activeDownloadCount: Int { downloads.filter { $0.state == .downloading || $0.state == .queued }.count }
    var doneDownloadCount: Int { downloads.filter { $0.state == .done }.count }
    var currentDeletedCount: Int {
        SyncLogic.deletedMap(deletedEvents).values.filter { $0.isDeleted }.count
    }

    var syncStatusShort: String {
        // 2.3.8：把“正在同步 / 上次成功时间”直接显示在收藏页状态行，等待可见。
        if syncInProgress { return "同步中…" }
        if !persistedSync.lastError.isEmpty { return "同步未生效" }
        if persistedSync.syncedOnce, persistedSync.lastSyncAt > 0 {
            return "已同步 \(Format.clock(persistedSync.lastSyncAt))"
        }
        if persistedSync.syncedOnce { return "自动同步" }
        return "待同步"
    }

    var syncStatusLine: String {
        if syncInProgress { return "自动同步中…" }
        if !persistedSync.lastError.isEmpty {
            return "自动同步未生效：\(persistedSync.lastError)（可手动同步）"
        }
        if persistedSync.syncedOnce {
            let time = persistedSync.lastSyncAt > 0
                ? Format.clock(Int64(persistedSync.lastSyncAt)) : "--:--"
            return "自动同步已开启 · 已同步 \(favorites.count) 条收藏 · \(time)"
        }
        return "自动同步已开启 · 等待首次同步"
    }

    var themeColorScheme: ColorScheme? {
        switch settings.theme {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    // MARK: - Rebuild display (search / sort / grouping / pages)

    func rebuildDisplay() {
        let rebuildStartedAt = Date()
        defer {
            let ms = Int(Date().timeIntervalSince(rebuildStartedAt) * 1000)
            if ms >= 8 { DiagLog.log("perf", "rebuildDisplay page=\(page) songs=\(songs.count) took=\(ms)ms") }
        }
        // 设置页不显示列表：点「设置」时完全不需要构建 671 首的 plan / 收藏排序 / 搜索过滤。
        // 旧实现每次都 buildPlan，再在 SettingsView.onAppear 同步扫目录统计缓存 → 点设置明显卡。
        // 离开设置页时 selectPage(.library/...) 会重新 rebuildDisplay。
        if page == .settings {
            visibleSongs = []
            visibleTotal = 0
            visibleSubtitle = ""
            // 设置页期间发生影响列表的调用（排序/合并设置变化、sync 收藏/删除变化、扫描等）→ 返回列表时需重建。
            displayDirtyWhileSettings = true
            return
        }
        let activeSongs = songs.filter { !isDeleted($0) }

        // 收藏 → 当前曲库中的 song.id 集合（id 优先；旧收藏按文件名+大小回退）
        var favIds = Set<String>()
        if !favorites.isEmpty {
            for song in activeSongs {
                if favorites.contains(where: { SyncLogic.favoriteMatched($0, song: song) }) {
                    favIds.insert(song.id)
                }
            }
        }
        favoriteSongIds = favIds
        plan = LibraryOrganizer.buildPlan(songs: activeSongs, favoriteIds: favIds,
                                           organize: settings.autoOrganize,
                                           mergeSameName: settings.mergeSameName,
                                           sortMode: settings.sortMode)

        // 「我喜欢的」固定按收藏时间新→旧（与 Android FAV_ORDER 一致），不受本地音乐排序影响。
        // 合并组用组内被收藏成员的 addedAt；没有时间的老收藏垫后，按当前顺序倒序。
        if !favorites.isEmpty && !plan.favorites.isEmpty {
            plan.favorites = LibraryOrganizer.favoriteDisplaySongs(plan: plan, activeSongs: activeSongs,
                                                                   favoriteIds: favoriteSongIds,
                                                                   favorites: favorites)
        }

        // 2.3.2（对齐 Android ViewPager2 的预建双页）：云盘音乐 / 我喜欢的 两个列表一次算好，
        // 左右滑与点 tab 都不再 rebuildDisplay / buildPlan —— 只换引用（TabView.page 原生翻页）。
        if page == .library {
            var localSub = "曲库 \(plan.local.count) 首"
            if settings.autoOrganize {
                localSub += settings.mergeSameName ? " · 同名合并" : " · 同名分开"
            } else {
                localSub += " · 原文件名"
            }
            var favSub = "\(favorites.count) 条收藏"
            if settings.mergeSameName { favSub += " · 合并后 \(plan.favorites.count) 首" }
            if !favorites.isEmpty { favSub += " · \(syncStatusShort)" }

            libraryLocalBase = plan.local
            libraryFavoriteBase = plan.favorites
            libraryLocalSearchKeys = nil
            libraryFavoriteSearchKeys = nil
            libraryLocalBaseSubtitle = localSub
            libraryFavoriteBaseSubtitle = favSub
            libraryLocalTotal = plan.local.count
            libraryFavoriteTotal = plan.favorites.count
            applySearchFilter()
            return
        }

        var base: [Song] = []
        var subtitle = ""

        switch page {
        case .library:
            if libraryTab == .local {
                base = plan.local
                var s = "曲库 \(plan.local.count) 首"
                if settings.autoOrganize {
                    s += settings.mergeSameName ? " · 同名合并" : " · 同名分开"
                } else {
                    s += " · 原文件名"
                }
                subtitle = s
            } else {
                base = plan.favorites
                var s = "\(favorites.count) 条收藏"
                if settings.mergeSameName {
                    s += " · 合并后 \(plan.favorites.count) 首"
                }
                if !favorites.isEmpty { s += " · \(syncStatusShort)" }
                subtitle = s
            }
        case .recent:
            // 设备级最近播放：解析当前云盘库 → 已下载 → 本地导入；解析不到的过滤。
            let out = recentDisplaySongs(activeSongs: activeSongs)
            base = out
            subtitle = "最近播放 \(out.count) 首 · 最多保留 200 首"
        case .localMusic:
            // 本地音乐 = 云盘下载 + 本机导入 + 设备歌词（设备级，不跟账号）；「已下载」= 下载管理 / 文件。
            let done = downloadedDoneSongs()
            let imported = localSongs
            let all = done + imported
            base = LibraryOrganizer.sortSongs(all, mode: settings.sortMode, organize: settings.autoOrganize)
            subtitle = "本地音乐 \(all.count) 首（已下载 \(done.count) · 本机导入 \(imported.count)）· 设备本机"
        case .downloaded:
            // 云盘手动下载（设备级）：不依赖当前账号云盘库；记录在、文件在就能看/播。
            let done = downloads.filter { $0.state == .done }.sorted { $0.updatedAt > $1.updatedAt }
            base = done.map { downloadedSong(for: $0) }
            let total = done.reduce(Int64(0)) { $0 + $1.size }
            subtitle = "已下载 \(done.count) 首 · \(Format.size(total))"
            if activeDownloadCount > 0 { subtitle += " · \(activeDownloadCount) 个下载中" }
        case .deleted:
            let map = SyncLogic.deletedMap(deletedEvents)
            let events = map.values.filter { $0.isDeleted }.sorted { $0.at > $1.at }
            base = events.map { Song(id: $0.songId ?? $0.key, name: $0.name, size: $0.size) }
            subtitle = "已从曲库删除 \(events.count) 首 · 可恢复"
        case .settings:
            base = []
            subtitle = ""
        }

        displayBaseSongs = base
        displayBaseSubtitle = subtitle
        displaySearchKeys = nil
        applySearchFilter()
        displayDirtyWhileSettings = false
    }

    /// 2.3.9：搜索只做过滤（预建 base + 预计算搜索索引），不重建 plan / 收藏匹配 / 整理。
    /// 由搜索提交（键盘搜索/搜索按钮/清空/失焦）调用；重建 plan 后也会调用一次来得到当前可见列表。
    /// 每次提交第一次会为当前 base 建一次 lowercased 索引（约 1140 条），之后同一份 base 的搜索只做 contains。
    private func applySearchFilter() {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if page == .library {
            if !q.isEmpty {
                if libraryLocalSearchKeys == nil {
                    libraryLocalSearchKeys = libraryLocalBase.map(searchHaystack)
                }
                if libraryFavoriteSearchKeys == nil {
                    libraryFavoriteSearchKeys = libraryFavoriteBase.map(searchHaystack)
                }
            }
            libraryLocalSongs = filterByKeys(libraryLocalBase, keys: libraryLocalSearchKeys ?? [], q: q)
            libraryFavoriteSongs = filterByKeys(libraryFavoriteBase, keys: libraryFavoriteSearchKeys ?? [], q: q)
            libraryLocalSubtitle = q.isEmpty ? libraryLocalBaseSubtitle
                : "找到 \(libraryLocalSongs.count) 首 · \(libraryLocalBaseSubtitle)"
            libraryFavoriteSubtitle = q.isEmpty ? libraryFavoriteBaseSubtitle
                : "找到 \(libraryFavoriteSongs.count) 首 · \(libraryFavoriteBaseSubtitle)"
            if libraryTab == .local {
                visibleSongs = libraryLocalSongs
                visibleTotal = libraryLocalTotal
                visibleSubtitle = libraryLocalSubtitle
            } else {
                visibleSongs = libraryFavoriteSongs
                visibleTotal = libraryFavoriteTotal
                visibleSubtitle = libraryFavoriteSubtitle
            }
            return
        }
        if q.isEmpty || page == .settings {
            visibleSongs = displayBaseSongs
            visibleTotal = displayBaseSongs.count
            visibleSubtitle = displayBaseSubtitle
            return
        }
        if displaySearchKeys == nil {
            if page == .deleted {
                displaySearchKeys = displayBaseSongs.map { $0.name.lowercased() }
            } else {
                displaySearchKeys = displayBaseSongs.map(searchHaystack)
            }
        }
        let filtered = filterByKeys(displayBaseSongs, keys: displaySearchKeys ?? [], q: q)
        visibleSongs = filtered
        visibleTotal = displayBaseSongs.count
        visibleSubtitle = "找到 \(filtered.count) 首 · \(displayBaseSubtitle)"
    }

    /// 当前页的定位目标（id 必须在 visibleSongs 中），触发 UI 滚动到居中。
    func locateCurrentIfPossible() {
        guard let cur = currentSong, page != .settings, searchText.isEmpty else { return }
        var target: String?
        switch page {
        case .library:
            if libraryTab == .local {
                let rep = plan.localRepByRawId[cur.id] ?? cur.id
                if plan.local.contains(where: { $0.id == rep }) { target = rep }
            } else {
                if let rep = plan.favoriteRepByRawId[cur.id], plan.favorites.contains(where: { $0.id == rep }) {
                    target = rep
                }
            }
        case .recent:
            if let rep = plan.localRepByRawId[cur.id],
               visibleSongs.contains(where: { $0.id == rep }) {
                target = rep
            } else if visibleSongs.contains(where: { $0.id == cur.id }) {
                target = cur.id
            }
        case .downloaded, .localMusic:
            if visibleSongs.contains(where: { $0.id == cur.id }) { target = cur.id }
        case .deleted, .settings:
            target = nil
        }
        guard let target else { return }
        locateTargetId = target
        locateTick &+= 1
    }

    /// 页面切换、返回时使用；如果当前歌就在列表里，即使不是同一版本也定位到代表行。
    func locateExistingCurrent() {
        locateCurrentIfPossible()
    }

    // MARK: - Favorites store persistence

    func saveFavoritesLocal() {
        guard !accountKey.isEmpty else { return }
        StoreIO.save(PersistedFavorites(owner: accountKey, favorites: favorites,
                                        favoriteRemoved: favoriteRemoved),
                     to: AppPaths.favorites)
    }

    func saveDeletedLocal() {
        guard !accountKey.isEmpty else { return }
        StoreIO.save(PersistedDeleted(owner: accountKey, events: deletedEvents), to: AppPaths.deleted)
    }

    func saveRecent() {
        StoreIO.save(recent, to: AppPaths.recent)
    }

    func loadAccountCaches(_ key: String) {
        AppPaths.ensureAccountDirs(key)
        chosenLyrics = StoreIO.load([String: LyricRecord].self, from: AppPaths.chosenLyricsFile(key)) ?? [:]
        lyricOffsets = StoreIO.load([String: OffsetRecord].self, from: AppPaths.offsetsFile(key)) ?? [:]
    }

    func persistChosenLyrics() {
        guard !accountKey.isEmpty else { return }
        StoreIO.save(chosenLyrics, to: AppPaths.chosenLyricsFile(accountKey))
    }

    func persistOffsets() {
        guard !accountKey.isEmpty else { return }
        StoreIO.save(lyricOffsets, to: AppPaths.offsetsFile(accountKey))
    }

    func saveCurrentAccountSnapshot() {
        guard !accountKey.isEmpty else { return }
        StoreIO.save(PersistedAccount(key: accountKey, label: accountLabel), to: AppPaths.account)
    }
}

extension Format {
    static func clock(_ millis: Int64) -> String {
        let d = Date(timeIntervalSince1970: Double(millis) / 1000.0)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }
}
