import Combine
import Darwin
import Foundation
import Network
import UIKit

/// 局域网「在线调试」HTTP 服务（默认端口 8899）。
///
/// 用途：手机和电脑连同一个 Wi-Fi 后，用浏览器 / curl 读取实时状态、扫描进度、曲库、
/// 诊断日志与当前屏幕截图，也可以远程触发扫描 / 同步 / 播放控制。
/// 只做局域网调试，不暴露 Cookie 值 / 密码 / 完整文件地址；开关在 设置 → 在线调试。
final class DebugServer: ObservableObject {
    static let shared = DebugServer()
    static let port: UInt16 = 8899

    @Published private(set) var isRunning = false
    @Published private(set) var isStarting = false
    @Published private(set) var currentAddress = ""
    @Published private(set) var lastError = ""

    private var listener: NWListener?
    private var shouldRun = false
    private var failedRetries = 0
    private let queue = DispatchQueue(label: "com.yunpanyinyue.cloudmusic.debugserver")

    private init() {}

    // MARK: - Lifecycle

    @MainActor
    func start() {
        shouldRun = true
        if listener != nil { refreshAddress(); return }
        guard let nwPort = NWEndpoint.Port(rawValue: Self.port) else { return }
        isStarting = true
        lastError = ""
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let newListener = try NWListener(using: params, on: nwPort)
            if !DemoSupport.isDemo {
                // 广告 Bonjour 服务：一是方便发现地址，二是触发 iOS「本地网络」权限弹窗。
                newListener.service = NWListener.Service(name: Self.bonjourName(), type: "_cloudmusic._tcp")
            }
            newListener.stateUpdateHandler = { [weak self, weak newListener] state in
                Task { @MainActor [weak self] in
                    guard let self, let newListener, self.listener === newListener else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.isStarting = false
                        self.lastError = ""
                        self.failedRetries = 0
                        self.currentAddress = Self.makeAddress()
                        DiagLog.log("debug", "server ready \(self.currentAddress) port=\(Self.port)")
                    case .failed(let error):
                        self.isRunning = false
                        self.isStarting = false
                        self.lastError = "启动失败：\(error.localizedDescription)"
                        self.currentAddress = ""
                        self.listener = nil
                        newListener.cancel()
                        DiagLog.log("debug", "server failed: \(error.localizedDescription)")
                        // 回前台 / 网络切换时 NWListener 偶尔会报 DefunctConnection；自动重建，最多 5 次。
                        if self.shouldRun {
                            self.failedRetries += 1
                            if self.failedRetries <= 5 {
                                DiagLog.log("debug", "server retry \(self.failedRetries)/5 in 1.2s")
                                Task { @MainActor [weak self] in
                                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                                    guard let self, self.shouldRun, self.listener == nil else { return }
                                    self.start()
                                }
                            }
                        }
                    case .waiting(let error):
                        self.isRunning = false
                        self.isStarting = false
                        self.lastError = "等待网络：\(error.localizedDescription)"
                    case .cancelled:
                        self.isRunning = false
                        self.isStarting = false
                        self.currentAddress = ""
                    @unknown default:
                        break
                    }
                }
            }
            newListener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener = newListener
            newListener.start(queue: queue)
        } catch {
            isStarting = false
            isRunning = false
            lastError = "启动失败：\(error.localizedDescription)"
            DiagLog.log("debug", "server start error: \(error.localizedDescription)")
        }
    }

    @MainActor
    func stop() {
        shouldRun = false
        failedRetries = 0
        let old = listener
        listener = nil
        old?.cancel()
        isRunning = false
        isStarting = false
        currentAddress = ""
        lastError = ""
    }

    @MainActor
    func refreshAddress() {
        guard listener != nil else { currentAddress = ""; return }
        currentAddress = Self.makeAddress()
    }

    @MainActor
    static func makeAddress() -> String {
        guard let ip = localIPv4() else { return "" }
        return "http://\(ip):\(port)"
    }

    @MainActor
    static func bonjourName() -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        let scalars = UIDevice.current.name.unicodeScalars.map { allowed.contains($0) ? String($0) : "-" }
        let cleaned = scalars.joined().trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return "CloudMusic-" + (cleaned.isEmpty ? "iOS" : String(cleaned.prefix(24)))
    }

    /// Wi-Fi 地址（en0 优先；兜底任一非回环 IPv4）。
    static func localIPv4() -> String? {
        var fallback: String?
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0 else { return nil }
        defer { freeifaddrs(pointer) }
        var current = pointer
        while let item = current {
            let interface = item.pointee
            let flags = Int32(interface.ifa_flags)
            if let address = interface.ifa_addr,
               (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0,
               address.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(address, socklen_t(address.pointee.sa_len),
                               &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    let name = String(cString: interface.ifa_name)
                    if name == "en0" { return ip }
                    if fallback == nil, !ip.hasPrefix("169.254.") { fallback = ip }
                }
            }
            current = interface.ifa_next
        }
        return fallback
    }

    // MARK: - HTTP connection handling

    private struct HTTPResponse {
        let status: Int
        let contentType: String
        let body: Data
    }

    private struct ParsedTarget {
        let path: String
        let query: [String: String]
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        // 防止半截请求长期占着连接。
        queue.asyncAfter(deadline: .now() + 12) { connection.cancel() }
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buf = buffer
            if let data { buf.append(data) }
            if let range = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(data: buf.subdata(in: 0..<range.lowerBound), encoding: .utf8) ?? ""
                self.route(head: head, connection: connection)
                return
            }
            if buf.count > 64_000 || isComplete || error != nil {
                let response = Self.jsonError(400, "请求格式错误或过大")
                self.send(response, on: connection)
                return
            }
            self.receive(connection, buffer: buf)
        }
    }

    private func route(head: String, connection: NWConnection) {
        let first = head.components(separatedBy: "\r\n").first ?? ""
        let parts = first.split(separator: " ", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else {
            send(Self.jsonError(400, "无法解析请求行"), on: connection)
            return
        }
        let method = parts[0].uppercased()
        let parsed = Self.parseTarget(parts[1])
        Task { @MainActor [weak self] in
            guard let self else { connection.cancel(); return }
            let response = await self.makeResponse(method: method, path: parsed.path, query: parsed.query)
            self.send(response, on: connection)
        }
    }

    private static func parseTarget(_ raw: String) -> ParsedTarget {
        let target: String
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            target = raw
        } else if raw.hasPrefix("/") {
            target = "http://localhost" + raw
        } else {
            target = "http://localhost/" + raw
        }
        let comps = URLComponents(string: target)
        let path = comps?.path ?? "/"
        var query: [String: String] = [:]
        for item in comps?.queryItems ?? [] {
            if let value = item.value { query[item.name] = value }
        }
        return ParsedTarget(path: path.isEmpty ? "/" : path, query: query)
    }

    private func send(_ response: HTTPResponse, on connection: NWConnection) {
        let reasons: [Int: String] = [
            200: "OK", 204: "No Content", 400: "Bad Request", 404: "Not Found",
            405: "Method Not Allowed", 409: "Conflict", 500: "Internal Server Error"
        ]
        var header = "HTTP/1.1 \(response.status) \(reasons[response.status] ?? "OK")\r\n"
        header += "Content-Type: \(response.contentType)\r\n"
        header += "Content-Length: \(response.body.count)\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
        header += "Access-Control-Allow-Headers: Content-Type\r\n"
        header += "Cache-Control: no-store\r\n"
        header += "Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(response.body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - Response helpers

    private static func jsonData(_ object: Any, pretty: Bool = false) -> Data {
        var options: JSONSerialization.WritingOptions = [.sortedKeys]
        if pretty { options.insert(.prettyPrinted) }
        return (try? JSONSerialization.data(withJSONObject: object, options: options)) ?? Data("{}".utf8)
    }

    private static func jsonResponse(_ object: Any, status: Int = 200, pretty: Bool = false) -> HTTPResponse {
        HTTPResponse(status: status, contentType: "application/json; charset=utf-8",
                     body: jsonData(object, pretty: pretty))
    }

    private static func textResponse(_ text: String, status: Int = 200) -> HTTPResponse {
        HTTPResponse(status: status, contentType: "text/plain; charset=utf-8", body: Data(text.utf8))
    }

    private static func jsonError(_ status: Int, _ message: String, hint: String? = nil) -> HTTPResponse {
        var payload: [String: Any] = ["ok": false, "error": message, "status": status]
        if let hint { payload["hint"] = hint }
        return jsonResponse(payload, status: status, pretty: true)
    }

    // MARK: - Router

    @MainActor
    private func makeResponse(method: String, path: String, query: [String: String]) async -> HTTPResponse {
        if method == "OPTIONS" {
            return HTTPResponse(status: 204, contentType: "text/plain; charset=utf-8", body: Data())
        }
        if method == "GET" {
            switch path {
            case "/", "/help", "/api":
                return Self.jsonResponse(Self.helpPayload(), pretty: true)
            case "/status", "/state":
                return Self.jsonResponse(Self.statusPayload(), pretty: query["pretty"] == "1")
            case "/songs":
                return Self.jsonResponse(Self.songsPayload(query), pretty: query["pretty"] == "1")
            case "/logs":
                let tail = max(1, min(2000, Int(query["tail"] ?? "") ?? 200))
                return Self.textResponse(Self.logsText(tail: tail))
            case "/session":
                let session = await Self.sessionPayload()
                return Self.jsonResponse(session, pretty: true)
            case "/online/sources":
                return Self.jsonResponse(Self.onlineSourcesPayload(), pretty: true)
            case "/screenshot.png", "/screenshot":
                if let png = Self.captureScreenshotPNG() {
                    return HTTPResponse(status: 200, contentType: "image/png", body: png)
                }
                return Self.jsonError(500, "截图失败：当前没有可用的前台窗口")
            case "/action/scan", "/action/sync", "/action/play", "/action/pause", "/action/resume",
                 "/action/toggle", "/action/next", "/action/prev", "/action/seek",
                 "/action/lx-test", "/action/lx-search", "/action/lx-play", "/action/cloud-refresh":
                return Self.jsonError(405, "这是动作接口，请使用 POST", hint: "curl -X POST http://<手机IP>:8899\(path)")
            default:
                return Self.jsonError(404, "未知路径：\(path)", hint: "GET / 查看可用接口")
            }
        }
        if method == "POST" {
            switch path {
            case "/action/scan":
                return actionScan()
            case "/action/sync":
                return actionSync()
            case "/action/play":
                return actionPlay(query)
            case "/action/pause":
                AppModel.shared.pause()
                DiagLog.log("debug", "action pause")
                return Self.jsonResponse(["ok": true, "action": "pause", "isPlaying": AppModel.shared.isPlaying], pretty: true)
            case "/action/resume":
                AppModel.shared.resume()
                DiagLog.log("debug", "action resume")
                return Self.jsonResponse(["ok": true, "action": "resume", "isPlaying": AppModel.shared.isPlaying], pretty: true)
            case "/action/toggle":
                AppModel.shared.togglePlay()
                DiagLog.log("debug", "action toggle")
                return Self.jsonResponse(["ok": true, "action": "toggle", "isPlaying": AppModel.shared.isPlaying], pretty: true)
            case "/action/next":
                AppModel.shared.next(auto: false)
                DiagLog.log("debug", "action next")
                return Self.jsonResponse(["ok": true, "action": "next"], pretty: true)
            case "/action/prev":
                AppModel.shared.previous()
                DiagLog.log("debug", "action prev")
                return Self.jsonResponse(["ok": true, "action": "prev"], pretty: true)
            case "/action/seek":
                guard let raw = query["seconds"], let s = Double(raw) else {
                    return Self.jsonError(400, "缺少秒数", hint: "POST /action/seek?seconds=30")
                }
                AppModel.shared.seek(to: s, resumeIfPaused: true)
                DiagLog.log("debug", "action seek seconds=\(s)")
                return Self.jsonResponse(["ok": true, "action": "seek", "seconds": s], pretty: true)
            case "/action/lx-test":
                return await actionLxTest()
            case "/action/lx-search":
                return await actionLxSearch(query)
            case "/action/lx-play":
                return await actionLxPlay(query)
            case "/action/cloud-refresh":
                return await actionCloudRefresh()
            default:
                return Self.jsonError(404, "未知动作：\(path)", hint: "GET / 查看可用接口")
            }
        }
        return Self.jsonError(405, "Method Not Allowed", hint: "支持 GET / POST")
    }

    @MainActor
    private func actionScan() -> HTTPResponse {
        let m = AppModel.shared
        guard m.authState == .loggedIn, !m.accountKey.isEmpty else {
            return Self.jsonError(409, "请先登录天翼云盘")
        }
        guard !m.isScanning else {
            return Self.jsonError(409, "扫描已在运行", hint: "GET /status 查看 scan 进度")
        }
        Task { @MainActor in await m.scan() }
        DiagLog.log("debug", "action scan accepted")
        return Self.jsonResponse(["ok": true, "action": "scan", "accepted": true,
                                  "message": "已开始扫描；扫描时列表会边扫边出，GET /status 或 /songs 可看实时进度"], pretty: true)
    }

    @MainActor
    private func actionSync() -> HTTPResponse {
        let m = AppModel.shared
        guard m.authState == .loggedIn else {
            return Self.jsonError(409, "请先登录天翼云盘")
        }
        Task { @MainActor in m.requestManualSync() }
        DiagLog.log("debug", "action sync accepted")
        return Self.jsonResponse(["ok": true, "action": "sync", "accepted": true], pretty: true)
    }

    @MainActor
    private func actionPlay(_ query: [String: String]) -> HTTPResponse {
        let m = AppModel.shared
        guard let id = query["id"] ?? query["songId"], !id.isEmpty else {
            return Self.jsonError(400, "缺少歌曲 id", hint: "POST /action/play?id=<songId>；先 GET /songs 查 id")
        }
        let fromVisible = m.visibleSongs.contains(where: { $0.id == id })
        guard let song = m.visibleSongs.first(where: { $0.id == id })
                ?? m.songs.first(where: { $0.id == id }) else {
            return Self.jsonError(404, "找不到歌曲 id=\(id)")
        }
        let list = fromVisible ? m.visibleSongs : (m.songs.isEmpty ? [song] : m.songs)
        m.playSong(song, in: list)
        m.isLyricsPage = false
        m.openPlayer()
        DiagLog.log("debug", "action play id=\(id) title=\(m.displayTitle(song))")
        return Self.jsonResponse(["ok": true, "action": "play", "id": song.id,
                                  "title": m.displayTitle(song), "artist": m.displayArtist(song)], pretty: true)
    }

    // MARK: - LX online sources (debug / Actions test only)

    @MainActor
    private static func onlineSourcesPayload() -> [String: Any] {
        let m = AppModel.shared
        let list: [[String: Any]] = m.onlineSources.sources.map { s in
            ["id": s.id, "name": s.name, "type": s.type, "baseUrl": s.baseUrl, "enabled": s.enabled]
        }
        return [
            "enabled": m.onlineSources.enabled,
            "quality": m.onlineSources.quality,
            "count": list.count,
            "enabledCount": m.onlineSources.enabledCount,
            "defaultsAreEmpty": OnlineSourcesConfig.empty.sources.isEmpty,
            "seedSourceCount": OnlineSourcesStore.loadSeedSources().count,
            "hasIkun": list.contains(where: { ($0["id"] as? String) == "lx-ikun" }),
            "hasSixyin": list.contains(where: { ($0["id"] as? String) == "lx-sixyin" }),
            "sources": list,
            "summary": m.onlineEnabledSummary
        ]
    }

    @MainActor
    private func actionLxTest() async -> HTTPResponse {
        let started = Date()
        let results = await AppModel.shared.testAllOnlineSources()
        let passed = results.filter { $0.ok }.count
        let arr: [[String: Any]] = results.map {
            ["id": $0.id, "name": $0.name, "ok": $0.ok, "message": $0.message, "ms": $0.ms]
        }
        return Self.jsonResponse([
            "ok": passed == results.count && !results.isEmpty,
            "total": results.count, "passed": passed,
            "ms": Int(Date().timeIntervalSince(started) * 1000),
            "results": arr
        ], pretty: true)
    }

    @MainActor
    private func actionLxSearch(_ query: [String: String]) async -> HTTPResponse {
        guard let q = query["q"]?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else {
            return Self.jsonError(400, "缺少 q", hint: "POST /action/lx-search?q=晴天")
        }
        let started = Date()
        let outcome = await AppModel.shared.searchOnline(q)
        AppModel.shared.onlineDebugTracks = outcome.tracks
        let sample: [[String: Any]] = outcome.tracks.prefix(12).map {
            ["key": $0.key, "platform": $0.platform, "name": $0.name, "artist": $0.artist,
             "sourceLabel": $0.sourceLabel, "quality": $0.qualitySummary,
             "size": $0.sizeLabel, "estimated": $0.sizeEstimated, "sizeBytes": $0.sizeBytes]
        }
        DiagLog.log("online", "debug search q=\(q) tracks=\(outcome.tracks.count) errors=\(outcome.errors.count)")
        return Self.jsonResponse([
            "ok": !outcome.tracks.isEmpty,
            "query": q, "count": outcome.tracks.count,
            "ms": Int(Date().timeIntervalSince(started) * 1000),
            "errors": outcome.errors, "sample": sample
        ], pretty: true)
    }

    @MainActor
    private func actionLxPlay(_ query: [String: String]) async -> HTTPResponse {
        let m = AppModel.shared
        let index = Int(query["index"] ?? "0") ?? 0
        guard m.onlineDebugTracks.indices.contains(index) else {
            return Self.jsonError(400, "没有可试听的 LX 搜索结果", hint: "先 POST /action/lx-search?q=晴天")
        }
        let track = m.onlineDebugTracks[index]
        let started = Date()
        do {
            let resolved = try await m.resolveOnline(track)
            // debug 场景可能停在 24-lyric-search 的 sheet；先关掉它再打开正在播放页。
            m.isShowingLyricSearch = false
            m.lyricSearchSong = nil
            m.playOnline(track: track, resolved: resolved)
            return Self.jsonResponse([
                "ok": true, "index": index, "key": track.key,
                "platform": track.platform, "name": track.name, "artist": track.artist,
                "quality": resolved.qualityLabel, "format": resolved.format,
                "host": resolved.url.host ?? "",
                "ms": Int(Date().timeIntervalSince(started) * 1000)
            ], pretty: true)
        } catch {
            return Self.jsonError(502, "LX 试听失败：\(error.localizedDescription)")
        }
    }

    /// B 轻量刷新 `/云盘音乐` 的手动触发（真机验收 / 调试用）。
    @MainActor
    private func actionCloudRefresh() async -> HTTPResponse {
        let m = AppModel.shared
        let before = m.songs.count
        await m.refreshCloudFolderLight(reason: "debug")
        return Self.jsonResponse([
            "ok": true,
            "songsBefore": before,
            "songsAfter": m.songs.count,
            "added": m.cloudFolderRefreshLastAdded,
            "updated": m.cloudFolderRefreshLastUpdated,
            "files": m.cloudFolderRefreshLastFiles,
            "reason": m.cloudFolderRefreshLastReason,
            "scanRootIsCloudMusicFolder": false,
            "deletionApplied": false,
            "note": "iOS 扫描根=云盘根 /，按 B 口径只增改不删；失败只写 DiagLog"
        ], pretty: true)
    }

    // MARK: - Payloads

    private static func pageName(_ page: AppPage) -> String {
        switch page {
        case .library: return "library"
        case .recent: return "recent"
        case .localMusic: return "localMusic"
        case .downloaded: return "downloaded"
        case .deleted: return "deleted"
        case .settings: return "settings"
        }
    }

    private static func authName(_ state: AuthState) -> String {
        switch state {
        case .checking: return "checking"
        case .loggedOut: return "loggedOut"
        case .loggedIn: return "loggedIn"
        }
    }

    @MainActor
    private static func scanPayload(_ m: AppModel) -> [String: Any] {
        ["isScanning": m.isScanning, "failed": m.scanFailed, "found": m.scanFound,
         "folders": m.scanFolders, "pages": m.scanPages, "message": m.scanMessage,
         "liveListCount": m.songs.count, "visible": m.visibleSongs.count]
    }

    @MainActor
    private static func currentSongPayload(_ m: AppModel) -> Any {
        guard let s = m.currentSong else { return NSNull() }
        return ["id": s.id, "title": m.displayTitle(s), "artist": m.displayArtist(s),
                "rawName": s.name, "size": s.size]
    }

    @MainActor
    private static func statusPayload() -> [String: Any] {
        let m = AppModel.shared
        let stats = m.cacheStats
        let settings: [String: Any] = [
            "debugServerEnabled": m.settings.debugServerEnabled,
            "showHints": m.settings.showHints,
            "autoOrganize": m.settings.autoOrganize,
            "mergeSameName": m.settings.mergeSameName,
            "preload": m.settings.preload,
            "cacheLimitMB": m.settings.cacheLimitMB,
            "autoSyncToast": m.settings.autoSyncToast,
            "theme": m.settings.theme.rawValue,
            "sortMode": m.settings.sortMode,
            "lyricColorIndex": m.settings.lyricColorIndex,
            "diagEnabled": m.settings.diagEnabled,
            "verboseLog": m.settings.verboseLog
        ]
        let playback: [String: Any] = [
            "current": currentSongPayload(m),
            "isPlaying": m.isPlaying,
            "isPreparing": m.isPreparing,
            "progress": m.progress,
            "duration": m.duration,
            "mode": m.playModeName,
            "queueCount": m.queue.count,
            "queueIndex": m.queueIndex,
            "error": m.playbackError ?? "",
            "lyricsCount": m.lyrics.count,
            "lyricsLoading": m.lyricsLoading,
            "lyricsMessage": m.lyricsMessage,
            "currentLine": m.currentLine,
            "lyricOffsetMs": m.lyricOffsetMs,
            // 诊断：当前歌实际从存储读到的偏移（per-song，无记录=0）+ 账号 / 设备 offset 条数。
            "lyricOffsetFromStore": m.currentSong.map { m.offset(for: $0) } ?? 0,
            "lyricOffsets": m.lyricOffsets.count,
            "chosenLyrics": m.chosenLyrics.count,
            "deviceLyricOffsets": m.deviceLyrics.offsets.count
        ]
        let sync: [String: Any] = [
            "inProgress": m.syncInProgress,
            "dirty": m.persistedSync.dirty,
            "syncedOnce": m.persistedSync.syncedOnce,
            "lastFile": m.persistedSync.lastFile,
            "lastSyncAt": m.persistedSync.lastSyncAt,
            "lastError": m.persistedSync.lastError,
            "status": m.syncStatusShort,
            "statusLine": m.syncStatusLine,
            "lastTookMs": m.syncLastTookMs,
            "lastTrigger": m.syncLastTrigger
        ]
        let cache: [String: Any] = [
            "lyricFiles": stats.lyricFiles, "lyricBytes": stats.lyricBytes,
            "coverFiles": stats.coverFiles, "coverBytes": stats.coverBytes,
            "audioFiles": stats.audioFiles, "audioBytes": stats.audioBytes,
            "downloadFiles": stats.downloadFiles, "downloadBytes": stats.downloadBytes,
            "logBytes": stats.logBytes, "totalBytes": stats.totalBytes
        ]
        let server = DebugServer.shared
        let debug: [String: Any] = [
            "address": server.currentAddress,
            "port": Int(Self.port),
            "isRunning": server.isRunning,
            "isStarting": server.isStarting,
            "lastError": server.lastError
        ]
        let library: [String: Any] = [
            "songs": m.songs.count,
            "planLocal": m.plan.local.count,
            "favorites": m.favorites.count,
            "planFavorites": m.plan.favorites.count,
            "favoriteMatched": m.favoriteSongIds.count,
            "visible": m.visibleSongs.count,
            "visibleTotal": m.visibleTotal,
            "subtitle": m.visibleSubtitle,
            "deleted": m.currentDeletedCount,
            "recent": m.recent.count,
            "downloadsDone": m.doneDownloadCount,
            "downloadsActive": m.activeDownloadCount,
            "localSongs": m.localSongs.count,
            "localMediaCount": m.localMediaCount,
            "localOnlyMode": m.isLocalOnlyMode,
            "deviceLyricsChosen": m.deviceLyrics.chosen.count,
            "deviceLyricsAuto": m.deviceLyrics.auto.count,
            "deviceLyricsOffsets": m.deviceLyrics.offsets.count,
            "hasDeviceMedia": m.hasDeviceMedia
        ]
        return [
            "app": "云盘音乐",
            "version": AppModel.appVersion,
            "build": AppModel.appBuild,
            "time": ISO8601DateFormatter().string(from: Date()),
            "demo": m.isDemo,
            "auth": [
                "state": authName(m.authState),
                "account": m.accountLabel,
                "accountKeyPrefix": String(m.accountKey.prefix(8)),
                "notice": m.authNotice,
                "loginSheetOpen": m.isShowingLogin
            ],
            "page": pageName(m.page),
            "libraryTab": m.libraryTab == .local ? "local" : "favorites",
            "search": m.searchText,
            "scan": scanPayload(m),
            "library": library,
            "playback": playback,
            "sync": sync,
            "cache": cache,
            "settings": settings,
            "debugServer": debug,
            "cloudFolderRefresh": [
                "running": m.cloudFolderRefreshRunning,
                "lastReason": m.cloudFolderRefreshLastReason,
                "lastAdded": m.cloudFolderRefreshLastAdded,
                "lastUpdated": m.cloudFolderRefreshLastUpdated,
                "lastFiles": m.cloudFolderRefreshLastFiles,
                "lastAt": m.cloudFolderRefreshLastAt,
                "appIsActive": m.appIsActive,
                "scanRoot": "/",
                "deletionApplied": false
            ]
        ]
    }

    @MainActor
    private static func songPayload(_ song: Song, model m: AppModel) -> [String: Any] {
        ["id": song.id,
         "title": m.displayTitle(song),
         "artist": m.displayArtist(song),
         "rawName": song.name,
         "size": song.size,
         "sizeText": Format.size(song.size),
         "favorite": m.isFavorite(song),
         "downloaded": m.isDownloaded(song),
         "current": m.isCurrent(song)]
    }

    @MainActor
    private static func songsPayload(_ query: [String: String]) -> [String: Any] {
        let m = AppModel.shared
        let scope = (query["scope"] ?? "visible").lowercased()
        var list: [Song]
        switch scope {
        case "all", "raw":
            list = m.songs
        case "favorites":
            list = m.plan.favorites
        default:
            list = m.visibleSongs
        }
        let q = (query["q"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter { song in
                m.displayTitle(song).lowercased().contains(q)
                    || m.displayArtist(song).lowercased().contains(q)
                    || song.name.lowercased().contains(q)
            }
        }
        let limit = max(1, min(1000, Int(query["limit"] ?? "") ?? 200))
        let offset = max(0, Int(query["offset"] ?? "") ?? 0)
        let page = Array(list.dropFirst(offset).prefix(limit))
        return [
            "scope": scope,
            "total": list.count,
            "offset": offset,
            "limit": limit,
            "count": page.count,
            "page": pageName(m.page),
            "libraryTab": m.libraryTab == .local ? "local" : "favorites",
            "search": m.searchText,
            "scan": scanPayload(m),
            "songs": page.map { songPayload($0, model: m) }
        ]
    }

    private static func logsText(tail: Int) -> String {
        var data = Data()
        for url in [AppPaths.logRotated, AppPaths.logFile] {
            if let d = try? Data(contentsOf: url), !d.isEmpty { data.append(d) }
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.suffix(max(1, tail)).joined(separator: "\n") + "\n"
    }

    @MainActor
    private static func sessionPayload() async -> [String: Any] {
        let m = AppModel.shared
        let list = SessionStore.shared.cookies
        let webHas = await SessionStore.shared.webHasLoginCookie()
        return [
            "authState": authName(m.authState),
            "account": m.accountLabel,
            "accountKeyPrefix": String(m.accountKey.prefix(8)),
            "cookieCount": list.count,
            "hasCookieLoginUser": list.contains(where: { $0.name == "COOKIE_LOGIN_USER" && $0.value.count > 4 }),
            "cookies": list.map { ["name": $0.name, "domain": $0.domain, "path": $0.path] },
            "webViewHasLoginCookie": webHas,
            "sessionFileExists": AppPaths.exists(AppPaths.session),
            "note": "只列出 Cookie 名称/域名/路径，不返回 Cookie 值。"
        ]
    }

    @MainActor
    private static func helpPayload() -> [String: Any] {
        [
            "app": "云盘音乐 · iOS 在线调试",
            "version": AppModel.appVersion,
            "build": AppModel.appBuild,
            "usage": "手机和电脑连同一个 Wi-Fi，然后在电脑浏览器或 curl 访问 http://<手机IP>:8899/ （地址见 App 设置 → 在线调试）。仅局域网可访问，可在设置里关闭。",
            "get": [
                "/": "本帮助",
                "/status?pretty=1": "总状态：登录/扫描/曲库/播放/同步/缓存/设置/调试服务",
                "/songs?scope=visible|all|favorites&limit=200&offset=0&q=关键词": "歌曲列表（默认当前显示列表；扫描中即边扫边出的实时列表）",
                "/logs?tail=200": "诊断日志尾部（纯文本；tail 最大 2000 行）",
                "/session": "登录会话概况（Cookie 名称/域名/路径，不含值）",
                "/screenshot.png": "当前 App 屏幕截图（PNG）"
            ],
            "post": [
                "/action/scan": "开始扫描（列表会边扫边出）",
                "/action/sync": "手动云同步",
                "/action/play?id=<songId>": "播放指定歌曲并打开正在播放页（id 可先 GET /songs 查）",
                "/action/pause": "暂停",
                "/action/resume": "继续播放",
                "/action/toggle": "播放 / 暂停切换",
                "/action/next": "下一首",
                "/action/prev": "上一首",
                "/action/seek?seconds=30": "跳转到指定秒数（暂停时会自动播放）"
            ],
            "examples": [
                "curl http://<手机IP>:8899/status",
                "curl 'http://<手机IP>:8899/songs?scope=all&limit=100'",
                "curl 'http://<手机IP>:8899/logs?tail=100'",
                "curl -o screenshot.png http://<手机IP>:8899/screenshot.png",
                "curl -X POST http://<手机IP>:8899/action/scan",
                "curl -X POST 'http://<手机IP>:8899/action/play?id=<songId>'"
            ],
            "note": "不暴露 Cookie 值、密码、完整下载地址；debug 动作会写入诊断日志。"
        ]
    }

    // MARK: - Remote screenshot

    @MainActor
    private static func captureScreenshotPNG() -> Data? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else { return nil }
        let bounds = window.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(bounds: bounds, format: format)
        let image = renderer.image { _ in
            window.drawHierarchy(in: bounds, afterScreenUpdates: false)
        }
        return image.pngData()
    }
}
