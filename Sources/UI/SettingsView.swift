import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var debugServer = DebugServer.shared
    @State private var showCacheLimitSheet = false
    @State private var pendingAction: SettingsAction?

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    // 懒加载：设置页 8 张卡片；以前一次性建完所有卡片，点设置 / 滚动都重。
                    LazyVStack(spacing: 16) {
                        hintsCard
                        accountCard.id("account")
                        appearanceCard.id("appearance")
                        libraryCard.id("library")
                        cacheCard.id("cache")
                        syncCard.id("sync")
                        onlineCard.id("online")
                        diagnosticsCard.id("diagnostics")
                        debugCard.id("debug")
                        aboutCard.id("about")
                        Text("云盘音乐 · iOS \(AppModel.appVersion) (\(AppModel.appBuild))\n天翼云盘私人音乐库 · 自签版")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(C.dim)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .padding(.top, 6)
                            .padding(.bottom, 10)
                            .id("footer")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
                .onAppear {
                    model.refreshCacheStats()
                    debugServer.refreshAddress()
                    if let anchor = DemoSupport.settingsAnchor {
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            proxy.scrollTo(anchor, anchor: .top)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showCacheLimitSheet) {
            CacheLimitSheet()
        }
        .confirmationDialog(
            pendingAction?.title ?? "",
            isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }),
            titleVisibility: .visible,
            presenting: pendingAction
        ) { action in
            Button(action.buttonTitle, role: .destructive) {
                perform(action)
                pendingAction = nil
            }
            Button("取消", role: .cancel) { pendingAction = nil }
        } message: { action in
            Text(action.message)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            CircleIconButton(systemName: "chevron.left", size: 42, iconSize: 16) {
                Haptic.tap()
                model.selectPage(.library, tab: model.libraryTab)
            }
            Text("设置")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(C.text)
            Spacer()
            Text("v\(AppModel.appVersion) (\(AppModel.appBuild))")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(C.dim)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(C.surface2.opacity(0.7), in: Capsule(style: .continuous))
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    // MARK: - Sections

    private var hintsCard: some View {
        GlassCard(padding: 13, corner: 18) {
            toggleRow("显示设置提示",
                      hint: "关闭后，本页所有说明小字都会隐藏，设置项更清爽；默认开启。",
                      isOn: Binding(get: { model.settings.showHints },
                                    set: { model.settings.showHints = $0; Haptic.tap() }))
        }
    }

    private var accountCard: some View {
        SettingsSection(title: "账号", icon: "person.crop.circle") {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(C.accent.opacity(0.16)).frame(width: 44, height: 44)
                    Image(systemName: "cloud.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(C.accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.accountLabel.isEmpty ? "天翼云盘账号" : model.accountLabel)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(C.text)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Circle().fill(C.ok).frame(width: 6, height: 6)
                        Text("已登录 · 登录态仅保存在本机")
                            .font(.system(size: 11.5))
                            .foregroundStyle(C.sub)
                    }
                }
                Spacer(minLength: 0)
            }
            if model.settings.showHints {
                hintText("使用天翼云盘网页登录态；收藏、自定义歌词、歌词偏移与已删除记录会随这个账号同步到手机和电脑。退出登录不会删除按账号保留的歌词 / 封面缓存。")
            }
            HStack(spacing: 8) {
                Spacer()
                PillButton(title: "退出登录", icon: "rectangle.portrait.and.arrow.right",
                           filled: false, tint: C.danger, textColor: C.danger, fontSize: 13) {
                    pendingAction = .logout
                }
            }
        }
    }

    private var appearanceCard: some View {
        SettingsSection(title: "外观", icon: "paintpalette") {
            VStack(alignment: .leading, spacing: 8) {
                Text("主题")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(C.text)
                HStack(spacing: 8) {
                    themeButton("深色", icon: "moon.fill", mode: .dark)
                    themeButton("浅色", icon: "sun.max.fill", mode: .light)
                    themeButton("跟随系统", icon: "circle.lefthalf.filled", mode: .system)
                }
            }

            Divider().overlay(C.hairline)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("歌词颜色")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(C.text)
                    Spacer()
                    Text("当前：第 \(model.settings.lyricColorIndex + 1) 个色卡")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(C.dim)
                }
                HStack(spacing: 15) {
                    ForEach(0..<6, id: \.self) { idx in
                        let selected = model.settings.lyricColorIndex == idx
                        Button {
                            Haptic.tap()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.72)) {
                                model.setLyricColor(idx)
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(LyricPalette.swatch(index: idx, scheme: scheme))
                                    .frame(width: 20, height: 20)
                                if selected {
                                    Circle().stroke(C.text.opacity(0.9), lineWidth: 2)
                                        .frame(width: 30, height: 30)
                                }
                            }
                            .frame(width: 36, height: 36)
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if model.settings.showHints {
                    hintText("歌词颜色用于歌词页扫光、正在播放页两行歌词与底部播放条。")
                }
            }
        }
    }

    private func themeButton(_ title: String, icon: String, mode: ThemeMode) -> some View {
        let selected = model.settings.theme == mode
        return Button {
            Haptic.tap()
            model.settings.theme = mode
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(selected ? C.text : C.sub)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? C.surface2 : C.surface2.opacity(0.35)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(selected ? C.accent.opacity(0.8) : C.border.opacity(0.5), lineWidth: selected ? 1.2 : 0.7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var libraryCard: some View {
        SettingsSection(title: "曲库与播放", icon: "music.note.list") {
            toggleRow("自动整理曲库",
                      hint: "去掉 [mqms2]、(1) 等下载器后缀，纠正歌名 / 歌手顺序，屏蔽课程、有声书等非音乐；同名且体积差 < 0.5MB 的重复版本自动合并为一个。关闭后按原始文件名显示。",
                      isOn: Binding(get: { model.settings.autoOrganize },
                                    set: { model.settings.autoOrganize = $0; Haptic.tap() }))
            Divider().overlay(C.hairline)
            toggleRow("合并同名歌曲",
                      hint: "开启：同名歌曲（不论大小，含 Live / 现场版 / 括号版本说明）合并为一首，优先保留已收藏的版本，否则保留体积最大的。关闭：不同大小的同名版本分别保留。默认关闭。",
                      isOn: Binding(get: { model.settings.mergeSameName },
                                    set: { model.settings.mergeSameName = $0; Haptic.tap() }))
            Divider().overlay(C.hairline)
            toggleRow("预加载歌曲（滚动缓存）",
                      hint: "播放时后台把当前歌曲缓存到本地，并提前取好 / 缓存下一首；缓存上限 \(model.settings.cacheLimitMB) MB（默认 150 MB，可自定义 10–4096 MB），超出自动淘汰最旧（当前播放不淘汰）。手动下载单独存放，不参与淘汰。关闭后不再新增自动缓存；下一首直链仍会提前解析。",
                      isOn: Binding(get: { model.settings.preload },
                                    set: { model.settings.preload = $0; Haptic.tap() }))
            Divider().overlay(C.hairline)
            settingsNavRow(icon: "arrow.down.circle", title: "已从曲库下载的歌曲",
                           detail: model.doneDownloadCount == 0 ? "还没有手动下载的歌曲" : "已下载 \(model.doneDownloadCount) 首 · \(Format.size(model.cacheStats.downloadBytes))",
                           action: { model.selectPage(.downloaded) })
            Divider().overlay(C.hairline)
            settingsNavRow(icon: "trash", title: "已从曲库删除的歌曲",
                           detail: model.currentDeletedCount == 0 ? "没有已从曲库删除的歌曲" : "已删除 \(model.currentDeletedCount) 首 · 点击查看 / 恢复",
                           action: { model.selectPage(.deleted) })
            Divider().overlay(C.hairline)
            Button {
                Haptic.tap()
                showCacheLimitSheet = true
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("歌曲缓存上限")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(C.text)
                        if model.settings.showHints {
                            Text("当前 \(model.settings.cacheLimitMB) MB（默认 150 MB）· 点击修改")
                                .font(.system(size: 12))
                                .foregroundStyle(C.sub)
                        }
                    }
                    Spacer(minLength: 0)
                    Text("\(model.settings.cacheLimitMB) MB")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(C.accent)
                        .monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(C.dim)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var cacheCard: some View {
        SettingsSection(title: "缓存与存储", icon: "internaldrive") {
            VStack(spacing: 9) {
                statRow("歌词缓存", "\(model.cacheStats.lyricFiles) 个文件", "\(Format.cacheSize(model.cacheStats.lyricBytes))")
                statRow("封面缓存", "\(model.cacheStats.coverFiles) 个文件", "\(Format.cacheSize(model.cacheStats.coverBytes))")
                statRow("歌曲缓存（上限 \(model.settings.cacheLimitMB)MB）",
                        "\(model.cacheStats.audioFiles) 个文件", "\(Format.cacheSize(model.cacheStats.audioBytes))")
                statRow("下载缓存（手动下载，不自动清理）",
                        "\(model.cacheStats.downloadFiles) 个文件", "\(Format.cacheSize(model.cacheStats.downloadBytes))")
                statRow("诊断日志（2MB 滚动）", "", "\(Format.cacheSize(model.cacheStats.logBytes))")
                Divider().overlay(C.hairline)
                HStack {
                    Text("合计")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(C.text)
                    Spacer()
                    Text(Format.cacheSize(model.cacheStats.totalBytes))
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(C.text)
                        .monospacedDigit()
                }
            }

            Divider().overlay(C.hairline)

            VStack(spacing: 8) {
                cacheActionRow("清空歌词缓存（只删自动歌词）", icon: "text.quote") { pendingAction = .clearLyrics }
                cacheActionRow("清空封面缓存（只删封面图）", icon: "photo") { pendingAction = .clearCovers }
                cacheActionRow("清空歌曲缓存（只删自动缓存）", icon: "waveform") { pendingAction = .clearAudio }
                cacheActionRow("清空下载缓存（只删手动下载）", icon: "arrow.down.circle") { pendingAction = .clearDownloads }
                cacheActionRow("清空诊断日志（只删日志）", icon: "doc.text") { pendingAction = .clearLogs }
            }

            if model.settings.showHints {
                hintText("清空歌词 / 封面只影响当前账号；已选的“自定义歌词”、收藏与曲库不会删除。清空歌曲缓存不影响手动下载；清空下载缓存会同时移除「文件」App 里「云盘音乐下载」中的歌曲。")
            }
        }
    }

    private var syncCard: some View {
        SettingsSection(title: "云同步", icon: "arrow.triangle.2.circlepath") {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle().fill((model.persistedSync.lastError.isEmpty ? C.accent : C.amber).opacity(0.15))
                        .frame(width: 36, height: 36)
                    Image(systemName: model.syncInProgress ? "arrow.triangle.2.circlepath" : (model.persistedSync.lastError.isEmpty ? "checkmark.icloud.fill" : "exclamationmark.icloud.fill"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(model.persistedSync.lastError.isEmpty ? C.accent : C.amber)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.syncStatusLine)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(C.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if !model.persistedSync.lastFile.isEmpty {
                        Text("最新名单：\(model.persistedSync.lastFile)")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(C.sub)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text("还没有名单文件；有收藏 / 歌词 / 删除记录时自动创建")
                            .font(.system(size: 11.5))
                            .foregroundStyle(C.dim)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                PillButton(title: model.syncInProgress ? "同步中…" : "立即同步云端数据",
                           icon: "arrow.triangle.2.circlepath",
                           fontSize: 13, horizontal: 12, vertical: 9) {
                    model.requestManualSync()
                }
                .disabled(model.syncInProgress)
                Spacer(minLength: 0)
            }

            Divider().overlay(C.hairline)

            toggleRow("同步提示弹窗",
                      hint: "默认开启：自动 / 手动同步的进行中、排队、成功、失败都会在顶部弹 Toast；关闭后这些同步提示全部不弹。同步、失败重试与错误状态仍照常运行，设置页 / 在线调试仍可看同步状态。",
                      isOn: Binding(get: { model.settings.autoSyncToast },
                                    set: { model.settings.autoSyncToast = $0; Haptic.tap() }))

            if model.settings.showHints {
                hintText("收藏、自定义歌词、歌词偏移与已删除记录（含恢复记录）都保存在云盘根目录同一份「云盘音乐收藏名单-*.json」里，手机 / 电脑共用，只保留最新一份。启动、登录、扫描、切回 App、每 2 分钟以及修改后 0.7 秒会自动同步；自动没有生效时可点「立即同步」。")
            }
        }
    }

    private var onlineCard: some View {
        SettingsSection(title: "在线音乐源", icon: "globe") {
            toggleRow("在线搜索与试听（LX 用户源）",
                      hint: "使用你自己配置的 LX Music 自定义音源脚本（.js）：聚合支持 search 的已启用源搜索、试听时按搜索源优先 + 配置顺序回退取链。默认不内置任何源。",
                      isOn: Binding(get: { model.onlineSources.enabled },
                                    set: { model.setOnlineSearchEnabled($0); Haptic.tap() }))
            Divider().overlay(C.hairline)
            settingsNavRow(icon: "slider.horizontal.3",
                           title: "管理在线音乐源（添加 / 编辑 / 测试）",
                           detail: model.onlineEnabledSummary) {
                model.onlineSheet = .sources
            }
            Divider().overlay(C.hairline)
            settingsNavRow(icon: "magnifyingglass",
                           title: "在线搜索与试听（LX）",
                           detail: "聚合 LX 搜索源 · 试听优先搜索源再回退取链 · 不写云盘库 / 本地音乐 / 最近播放") {
                model.onlineSheet = .search
            }
            if model.settings.showHints {
                hintText("iOS 本轮支持 LX 源搜索 / 试听（不写云盘队列、不写曲库 / 本地音乐 / 最近播放）；上传云盘目前仅 PC / Android 提供。17 个可用 LX 仅一次性导入为你的用户配置（online-sources.json，可删改启停）；不是内置默认源。")
            }
        }
    }

    private var diagnosticsCard: some View {
        SettingsSection(title: "诊断与日志", icon: "ladybug") {
            toggleRow("诊断日志",
                      hint: "记录播放、取链、歌词、同步等关键事件，便于排查问题；只写在本机，不上传。关闭后不再新增记录。",
                      isOn: Binding(get: { model.settings.diagEnabled },
                                    set: { model.settings.diagEnabled = $0; DiagLog.enabled = $0; Haptic.tap() }))
            Divider().overlay(C.hairline)
            toggleRow("详细日志（扫描 / 列表逐步记录）",
                      hint: "记录每一页扫描的文件夹、页数与新增歌曲数；排查扫描问题时打开。",
                      isOn: Binding(get: { model.settings.verboseLog },
                                    set: { model.settings.verboseLog = $0; Haptic.tap() }))
            Divider().overlay(C.hairline)
            cacheActionRow("导出诊断日志到「文件」App", icon: "square.and.arrow.up") {
                model.exportDiagnostics()
            }
            cacheActionRow("清空诊断日志", icon: "trash") { pendingAction = .clearLogs }
            if model.settings.showHints {
                hintText("导出到「文件」App → 我的 iPhone → 云盘音乐 → 云盘音乐日志；日志会附上版本、账号标识（脱敏）与关键事件，不包含 Cookie、密码或完整文件地址。")
            }
        }
    }

    private var debugCard: some View {
        SettingsSection(title: "在线调试", icon: "wifi") {
            toggleRow("局域网在线调试（HTTP :8899）",
                      hint: "开启后，同一 Wi-Fi 下的电脑可用浏览器 / curl 读取状态、扫描进度、实时曲库、日志并截图；也能远程触发扫描、同步与播放。仅局域网可访问，关闭即停止。",
                      isOn: Binding(get: { model.settings.debugServerEnabled },
                                    set: { model.settings.debugServerEnabled = $0; Haptic.tap() }))
            if model.settings.debugServerEnabled {
                Divider().overlay(C.hairline)
                HStack(spacing: 8) {
                    Circle()
                        .fill(debugServer.isRunning ? C.ok : (debugServer.isStarting ? C.amber : C.danger))
                        .frame(width: 7, height: 7)
                    Text(debugServer.isRunning ? "运行中" : (debugServer.isStarting ? "启动中…" : "未启动"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(C.text)
                    Text("端口 8899")
                        .font(.system(size: 11.5, design: .rounded))
                        .foregroundStyle(C.dim)
                    Spacer(minLength: 0)
                    Button("刷新地址") {
                        Haptic.tap()
                        debugServer.refreshAddress()
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(C.accent)
                    .buttonStyle(.plain)
                }
                if debugServer.isRunning {
                    if debugServer.currentAddress.isEmpty {
                        Text("未连接 Wi-Fi：请让手机和电脑连同一个 Wi-Fi。")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(C.amber)
                    } else {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(debugServer.currentAddress)
                                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                                .foregroundStyle(C.accent)
                                .textSelection(.enabled)
                            Button {
                                Haptic.tap()
                                UIPasteboard.general.string = debugServer.currentAddress
                                model.showToast("已复制调试地址")
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text("复制地址")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(C.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(C.accentSoft, in: Capsule(style: .continuous))
                            }
                            .buttonStyle(PressScaleStyle(scale: 0.95))
                        }
                    }
                    hintText("常用：/ 帮助 · /status 总状态 · /songs 实时曲库 · /logs 日志 · /screenshot.png 屏幕截图。\nPOST 动作：/action/scan、/action/sync、/action/play?id=…、/action/pause|resume|toggle|next|prev、/action/seek?seconds=30。")
                } else if !debugServer.lastError.isEmpty {
                    Text(debugServer.lastError)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(C.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if model.settings.showHints {
                    hintText("首次开启会弹出「本地网络」权限，请点允许（未弹窗可到 系统设置 → 隐私与安全性 → 本地网络 打开）。需要手机和电脑在同一个 Wi-Fi；不暴露 Cookie 值、密码或完整下载地址；不需要调试时建议关闭。")
                }
            }
        }
    }

    private var aboutCard: some View {
        SettingsSection(title: "关于", icon: "info.circle") {
            HStack(spacing: 12) {
                Image("Logo")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("云盘音乐")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(C.text)
                    Text("版本 \(AppModel.appVersion)（\(AppModel.appBuild)）· iOS 自签版")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(C.sub)
                    Text("天翼云盘 · 私人音乐库")
                        .font(.system(size: 11.5))
                        .foregroundStyle(C.dim)
                }
                Spacer(minLength: 0)
            }

            if model.settings.showHints {
                hintText("云盘音乐是个人出于兴趣做的免费工具：不收费、无广告、无会员功能。音乐文件来自你自己的天翼云盘，App 只读取你自己账号下的文件。")
            }

            Button {
                Haptic.tap()
                model.openSupport()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "gift.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(C.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("打赏作者 · 为爱发电")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(C.text)
                        Text("支付宝扫码 · 完全自愿，不影响任何功能")
                            .font(.system(size: 11.5))
                            .foregroundStyle(C.sub)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(C.dim)
                }
                .padding(12)
                .background(C.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(C.accent.opacity(0.25), lineWidth: 0.8))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.98))

            Text("登录会话与缓存只保存在本机；除你自己云盘里的同步名单外，不上传任何数据。")
                .font(.system(size: 11))
                .foregroundStyle(C.dim)
                .lineSpacing(2)
        }
    }

    // MARK: - Row helpers

    private func toggleRow(_ title: String, hint: String?, isOn: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 10) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(C.text)
                Spacer(minLength: 0)
                Toggle("", isOn: isOn)
                    .labelsHidden()
                    .tint(C.accent)
                    .scaleEffect(0.9)
            }
            if model.settings.showHints, let hint {
                hintText(hint)
            }
        }
    }

    private func hintText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(C.sub)
            .lineSpacing(2.5)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func settingsNavRow(icon: String, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(C.accent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(C.text)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(C.sub)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(C.dim)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func statRow(_ title: String, _ detail: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(C.sub)
                .lineLimit(2)
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(C.dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(C.text)
                .monospacedDigit()
        }
    }

    private func cacheActionRow(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(C.sub)
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(C.text)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(C.dim)
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private func perform(_ action: SettingsAction) {
        switch action {
        case .clearLyrics: model.clearLyricCache()
        case .clearCovers: model.clearCoverCache()
        case .clearAudio: model.clearAudioCache()
        case .clearDownloads: model.clearDownloadCache()
        case .clearLogs:
            model.clearDiagnostics()
            refreshCacheStatsAfterLog()
        case .logout:
            withAnimation(.easeInOut(duration: 0.25)) {
                model.logout()
            }
        }
    }

    private func refreshCacheStatsAfterLog() {
        model.refreshCacheStats()
    }
}

enum SettingsAction: Identifiable {
    case clearLyrics, clearCovers, clearAudio, clearDownloads, clearLogs, logout

    var id: String {
        switch self {
        case .clearLyrics: return "lyrics"
        case .clearCovers: return "covers"
        case .clearAudio: return "audio"
        case .clearDownloads: return "downloads"
        case .clearLogs: return "logs"
        case .logout: return "logout"
        }
    }

    var title: String {
        switch self {
        case .clearLyrics: return "清空歌词缓存？"
        case .clearCovers: return "清空封面缓存？"
        case .clearAudio: return "清空歌曲缓存？"
        case .clearDownloads: return "清空下载缓存？"
        case .clearLogs: return "清空诊断日志？"
        case .logout: return "退出登录？"
        }
    }

    var message: String {
        switch self {
        case .clearLyrics: return "只删除当前账号自动缓存的歌词文件；已选的“自定义歌词”、封面、曲库与收藏都会保留。"
        case .clearCovers: return "只删除当前账号的封面图片；歌词、曲库与收藏都会保留，之后会重新联网取封面。"
        case .clearAudio: return "只删除播放时自动缓存的歌曲；手动下载的歌曲、歌词、封面和曲库都会保留。"
        case .clearDownloads: return "删除所有手动下载的歌曲和下载记录（包括「文件」App 中「云盘音乐下载」里的文件）；自动缓存、歌词、封面和曲库都会保留。"
        case .clearLogs: return "只删除诊断日志；其它数据和缓存都不动。"
        case .logout: return "会退出天翼云盘并清理本机的收藏、删除记录、曲库与当前登录态；按账号保存的歌词 / 封面缓存和手动下载会保留。云盘里的同步名单不会被删除。"
        }
    }

    var buttonTitle: String {
        switch self {
        case .clearLyrics: return "清空歌词缓存"
        case .clearCovers: return "清空封面缓存"
        case .clearAudio: return "清空歌曲缓存"
        case .clearDownloads: return "清空下载缓存"
        case .clearLogs: return "清空诊断日志"
        case .logout: return "退出登录"
        }
    }
}

// MARK: - Section wrapper

struct SettingsSection<Content: View>: View {
    let title: String
    let icon: String
    @EnvironmentObject private var model: AppModel
    private let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(C.accent)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(C.sub)
                    .tracking(0.6)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            GlassCard(padding: 14, corner: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    content
                }
            }
        }
    }
}

// MARK: - Cache limit sheet

struct CacheLimitSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("歌曲缓存上限")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(C.text)
                Spacer()
            }
            Text("可设 10–4096 MB，默认 150 MB。超出后自动淘汰最旧缓存；当前正在播放的歌曲、手动下载和歌词 / 封面不参与淘汰。")
                .font(.system(size: 12.5))
                .foregroundStyle(C.sub)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                TextField("150", text: $text)
                    .keyboardType(.numberPad)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(C.text)
                    .frame(maxWidth: .infinity)
                Text("MB")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(C.sub)
                    .padding(.trailing, 4)
            }
            .padding(.horizontal, 14)
            .frame(height: 64)
            .background(C.surface2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            HStack(spacing: 8) {
                ForEach([80, 120, 150, 300], id: \.self) { preset in
                    Button {
                        Haptic.tap()
                        text = "\(preset)"
                        error = ""
                    } label: {
                        Text("\(preset) MB")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(model.settings.cacheLimitMB == preset ? C.accent : C.sub)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(C.surface2.opacity(0.8), in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).stroke(model.settings.cacheLimitMB == preset ? C.accent.opacity(0.6) : C.border.opacity(0.6), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }
            }

            if !error.isEmpty {
                Text(error)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(C.danger)
            }

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                PillButton(title: "取消", filled: false, fontSize: 15, horizontal: 20, vertical: 12) {
                    dismiss()
                }
                Spacer(minLength: 0)
                PillButton(title: "确定", icon: "checkmark", fontSize: 15, horizontal: 24, vertical: 12) {
                    save()
                }
            }
        }
        .padding(20)
        .padding(.top, 8)
        .presentationDetents([.height(390)])
        .presentationDragIndicator(.visible)
        .onAppear { text = "\(model.settings.cacheLimitMB)" }
    }

    private func save() {
        guard let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              value >= 10, value <= 4096 else {
            error = "请输入 10–4096 之间的整数"
            return
        }
        model.settings.cacheLimitMB = value
        Haptic.success()
        dismiss()
    }
}
