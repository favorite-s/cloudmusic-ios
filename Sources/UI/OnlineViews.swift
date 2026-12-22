import SwiftUI
import UIKit

// MARK: - Online search & audition (LX user sources; existing style sheet; no main-layout changes)

struct OnlineSearchView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var tracks: [OnlineSearchTrack] = []
    @State private var errorLines: [String] = []
    @State private var searching = false
    @State private var searched = false
    @State private var resolvingKey: String?
    @State private var actionError = ""
    @State private var showSources = false
    @State private var didInit = false
    /// 2.3.10：聚合搜索增量进度（先到先显示）；total=0 表示还在加载音源脚本。
    @State private var searchCompleted = 0
    @State private var searchTotal = 0
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                C.bg.ignoresSafeArea()
                VStack(spacing: 10) {
                    searchBar
                    sourceLine
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)
            }
            .navigationTitle("在线搜索 · LX")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("管理音源") {
                        Haptic.tap()
                        showSources = true
                    }
                }
            }
        }
        .sheet(isPresented: $showSources) {
            OnlineSourcesView()
        }
        .onAppear {
            guard !didInit else { return }
            didInit = true
            // 2.3.10：与用户输入并行预加载脚本（磁盘缓存/镜像竞速），不要等点搜索才开始下载 17 个脚本。
            model.preloadOnlineSources()
            // 试听返回 / 再次打开：保留上次关键词与结果（不重新慢搜）；关闭搜索再开也还在。
            if !model.onlineLastSearchQuery.isEmpty, let last = model.onlineLastSearchOutcome,
               Date().timeIntervalSince1970 - model.onlineLastSearchAt < 300 {
                query = model.onlineLastSearchQuery
                tracks = last.tracks
                errorLines = last.errors
                searched = true
            }
        }
    }

    // MARK: Search bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(C.sub)
                TextField("聚合搜索：歌名 / 歌手", text: $query)
                    .font(.system(size: 15))
                    .foregroundStyle(C.text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .onSubmit { runSearch() }
                if !query.isEmpty {
                    Button {
                        query = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(C.sub)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(C.surface.opacity(0.94), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(C.border.opacity(0.7), lineWidth: 0.8))

            Button {
                Haptic.tap()
                runSearch()
            } label: {
                Text(searching ? "搜…" : "搜索")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .frame(height: 42)
                    .background(C.accent, in: Capsule(style: .continuous))
            }
            .buttonStyle(PressScaleStyle(scale: 0.95))
            .disabled(searching)
            .opacity(searching ? 0.65 : 1)
        }
    }

    private var sourceLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "globe")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(C.accent)
            Text(model.onlineEnabledSummary)
                .font(.system(size: 11.5))
                .foregroundStyle(C.sub)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var content: some View {
        if searching && tracks.isEmpty {
            VStack(spacing: 10) {
                ProgressView().tint(C.accent)
                Text("聚合搜索中…")
                    .font(.system(size: 13))
                    .foregroundStyle(C.sub)
                Text(searchTotal > 0
                     ? "已返回 \(searchCompleted)/\(searchTotal) 个平台，先到的结果会立刻显示"
                     : "正在加载音源脚本…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(C.dim)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !searched {
            startHint
        } else {
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 10) {
                    if !actionError.isEmpty { errorBanner(actionError) }
                    if searching { inlineSearchingRow }
                    if !searching, !errorLines.isEmpty { errorsCard }
                    if tracks.isEmpty {
                        emptyView
                    } else {
                        resultHeader
                        ForEach(tracks) { track in
                            OnlineResultRow(track: track,
                                            loading: resolvingKey == track.key,
                                            disabled: resolvingKey != nil && resolvingKey != track.key) {
                                play(track)
                            }
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    /// 2.3.10：已有部分结果时，在列表顶部显示“还在搜 x/y 个平台”，可先浏览/试听已返回的结果。
    private var inlineSearchingRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
                .tint(C.accent)
            Text(searchTotal > 0
                 ? "还在聚合：已返回 \(searchCompleted)/\(searchTotal) 个平台…"
                 : "正在聚合…")
                .font(.system(size: 11.5))
                .foregroundStyle(C.sub)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(C.surface.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var startHint: some View {
        // 按用户要求：去掉提示词，搜索页只保留搜索框 / 聚合结果；不放大段说明与管理按钮（管理音源在右上角）。
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var resultHeader: some View {
        HStack(spacing: 6) {
            Text("共 \(tracks.count) 条")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(C.text)
            Text("· \(Set(tracks.map { $0.sourceLabel }).count) 个搜索源 · \(Set(tracks.map { $0.platformName }).count) 个平台")
                .font(.system(size: 11.5))
                .foregroundStyle(C.sub)
            Spacer()
        }
        .padding(.top, 2)
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note.list")
                .font(.system(size: 30))
                .foregroundStyle(C.sub)
            Text("没有找到结果")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(C.text)
        }
        .padding(.top, 70)
    }

    private var errorsCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(C.amber)
                Text(tracks.isEmpty ? "源失败" : "部分源失败（其它平台结果保留）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(C.text)
                Spacer()
                if errorLines.count > 3 {
                    Text("\(errorLines.count) 条")
                        .font(.system(size: 11))
                        .foregroundStyle(C.sub)
                }
            }
            ForEach(Array(errorLines.prefix(4).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 11))
                    .foregroundStyle(C.sub)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if errorLines.count > 4 {
                Text("… 还有 \(errorLines.count - 4) 条，详见诊断日志")
                    .font(.system(size: 11))
                    .foregroundStyle(C.sub.opacity(0.85))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(C.surface.opacity(0.94), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(C.amber.opacity(0.25), lineWidth: 0.8))
    }

    private func errorBanner(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(C.danger)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(C.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: Actions

    private func runSearch() {
        let kw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty, !searching else { return }
        searchFocused = false
        searching = true
        searched = true
        actionError = ""
        resolvingKey = nil
        tracks = []
        errorLines = []
        searchCompleted = 0
        searchTotal = 0
        Task { @MainActor in
            let outcome = await model.searchOnline(kw) { progress in
                // 2.3.10：每完成一个来源就刷新（先到先显示）；慢的源不再拖住首屏。
                tracks = progress.tracks
                errorLines = progress.errors
                searchCompleted = progress.completed
                searchTotal = progress.total
            }
            tracks = outcome.tracks
            errorLines = outcome.errors
            searching = false
        }
    }

    private func play(_ track: OnlineSearchTrack) {
        guard resolvingKey == nil else { return }
        Haptic.tap()
        resolvingKey = track.key
        actionError = ""
        Task { @MainActor in
            do {
                let resolved = try await model.resolveOnline(track)
                model.playOnline(track: track, resolved: resolved)
                resolvingKey = nil
                dismiss()
            } catch {
                resolvingKey = nil
                let msg = "试听失败：\(error.localizedDescription)"
                actionError = msg
                model.showToast(msg, isError: true)
                DiagLog.log("online", "resolve fail \(track.platform) \(track.name): \(error.localizedDescription)")
            }
        }
    }
}

private struct OnlineResultRow: View {
    let track: OnlineSearchTrack
    let loading: Bool
    let disabled: Bool
    let onPlay: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(C.surface2)
                Image(systemName: "music.note")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(C.accent)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(track.name)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(C.text)
                        .lineLimit(1)
                    if !track.durationLabel.isEmpty {
                        Text(track.durationLabel)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(C.sub)
                    }
                }
                HStack(spacing: 5) {
                    Text(track.artist.isEmpty ? "未知歌手" : track.artist)
                        .font(.system(size: 12))
                        .foregroundStyle(C.sub)
                        .lineLimit(1)
                    if !track.sizeLabel.isEmpty {
                        // 2.3.10：显示大小 MB（搜索项带真实 size 时精确显示；否则按时长×最高音质估算，标“约”）。
                        Text("· \(track.sizeEstimated ? "约 " : "")\(track.sizeLabel)")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(C.sub)
                            .lineLimit(1)
                            .fixedSize()
                            .accessibilityLabel(track.sizeEstimated
                                                ? "大小约 \(track.sizeLabel)（按最高音质估算）"
                                                : "大小 \(track.sizeLabel)")
                    }
                }
                HStack(spacing: 5) {
                    Text(track.sourceLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(C.accent)
                    Text("· \(track.platformName) · 最高 \(track.qualitySummary.components(separatedBy: "最高 ").last ?? "")")
                        .font(.system(size: 10.5))
                        .foregroundStyle(C.sub)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)

            Button(action: onPlay) {
                Group {
                    if loading {
                        ProgressView().tint(.white).scaleEffect(0.8)
                    } else {
                        Text("试听")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 48, height: 32)
                .background(C.accent, in: Capsule(style: .continuous))
            }
            .buttonStyle(PressScaleStyle(scale: 0.95))
            .disabled(disabled || loading)
            .opacity((disabled || loading) ? 0.65 : 1)
        }
        .padding(10)
        .background(C.surface.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(C.border.opacity(0.65), lineWidth: 0.8))
    }
}

// MARK: - Manage LX sources (user connections)

struct OnlineSourcesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var results: [String: OnlineSourceTestResult] = [:]
    @State private var testingIDs: Set<String> = []
    @State private var testingAll = false
    @State private var editing: OnlineSource?
    @State private var pendingDelete: OnlineSource?

    private var sources: [OnlineSource] { model.onlineSources.sources }

    var body: some View {
        NavigationStack {
            ZStack {
                C.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 12) {
                        summaryCard
                        testSummary
                        if sources.isEmpty { emptyCard }
                        ForEach(sources) { source in
                            sourceCard(source)
                        }
                        footerNote
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 18)
                }
            }
            .navigationTitle("在线音乐源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("添加") {
                        Haptic.tap()
                        editing = OnlineSource(id: "", name: "", type: "lx", baseUrl: "", token: "", gdSource: "", enabled: true)
                    }
                }
            }
        }
        .sheet(item: $editing) { source in
            OnlineSourceEditorView(source: source)
        }
        .confirmationDialog(
            "删除 LX 音源？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { source in
            Button("删除「\(source.name)」", role: .destructive) {
                Haptic.tap()
                model.deleteOnlineSource(id: source.id)
                results.removeValue(forKey: source.id)
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: { source in
            Text("只删除你自己的用户配置，不会影响云盘文件；之后可在「添加」里重新加回。")
        }
        .onDisappear {
            testingIDs.removeAll()
            testingAll = false
        }
    }

    private var summaryCard: some View {
        GlassCard(padding: 14, corner: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    Image(systemName: "globe")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(C.accent)
                        .frame(width: 34, height: 34)
                        .background(C.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("LX 用户音源")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(C.text)
                        Text("默认 sources=[]，不内置；这是你自己的连接，可编辑 / 启停 / 删除")
                            .font(.system(size: 11.5))
                            .foregroundStyle(C.sub)
                            .lineLimit(2)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { model.onlineSources.enabled },
                        set: { v in Haptic.tap(); model.setOnlineSearchEnabled(v) }
                    ))
                    .labelsHidden()
                }
                HStack(spacing: 8) {
                    Text("共 \(sources.count) 个 · 已启用 \(sources.filter { $0.enabled }.count) 个")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(C.text)
                    Spacer()
                    Button {
                        Haptic.tap()
                        runTestAll()
                    } label: {
                        HStack(spacing: 5) {
                            if testingAll { ProgressView().tint(C.accent).scaleEffect(0.75) }
                            Text(testingAll ? "测试中…" : "测试全部")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(C.accent)
                        .padding(.horizontal, 11)
                        .frame(height: 30)
                        .background(C.accentSoft, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(PressScaleStyle(scale: 0.96))
                    .disabled(testingAll || sources.isEmpty)
                }
                Text("试听地址必须 Range 探测 HTTP 200/206；格式以响应 content-type 为准（audio/mp4 → m4a）。")
                    .font(.system(size: 11))
                    .foregroundStyle(C.sub)
            }
        }
    }

    @ViewBuilder
    private var testSummary: some View {
        if !results.isEmpty && !testingAll {
            let vals = sources.compactMap { results[$0.id] }
            let ok = vals.filter { $0.ok }.count
            if !vals.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: ok == vals.count ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(ok == vals.count ? C.ok : C.amber)
                    Text("连接测试：\(ok) / \(vals.count) 通过")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(C.text)
                    Spacer()
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private var emptyCard: some View {
        VStack(spacing: 8) {
            Text("还没有 LX 用户源")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(C.text)
            Text("点右上角「添加」填入你自己的 LX 脚本地址（https://…/latest.js）。\n不会内置任何源。")
                .font(.system(size: 12))
                .foregroundStyle(C.sub)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(C.surface.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func sourceCard(_ source: OnlineSource) -> some View {
        let testing = testingIDs.contains(source.id)
        let result = results[source.id]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Toggle("", isOn: Binding(
                    get: { source.enabled },
                    set: { v in Haptic.tap(); model.setOnlineSourceEnabled(id: source.id, enabled: v) }
                ))
                .labelsHidden()
                .scaleEffect(0.85)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(source.name.isEmpty ? "LX 音源" : source.name)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(C.text)
                            .lineLimit(1)
                        Text("LX 脚本")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(C.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(C.accentSoft, in: Capsule(style: .continuous))
                    }
                    Text(source.id + " · " + source.hostLabel)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(C.sub)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                Menu {
                    Button {
                        Haptic.tap()
                        editing = source
                    } label: {
                        Label("编辑", systemImage: "pencil")
                    }
                    Button {
                        Haptic.tap()
                        runTest(source)
                    } label: {
                        Label("测试连接", systemImage: "checkmark.shield")
                    }
                    Button(role: .destructive) {
                        Haptic.tap()
                        pendingDelete = source
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(C.sub)
                        .frame(width: 32, height: 32)
                        .background(C.surface2, in: Circle())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Button {
                    Haptic.tap()
                    runTest(source)
                } label: {
                    HStack(spacing: 4) {
                        if testing { ProgressView().tint(C.accent).scaleEffect(0.7) }
                        Text(testing ? "测试中…" : "测试连接")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(C.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(C.accentSoft, in: Capsule(style: .continuous))
                }
                .buttonStyle(PressScaleStyle(scale: 0.96))
                .disabled(testing || testingAll)
                if let result {
                    Image(systemName: result.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(result.ok ? C.ok : C.danger)
                    Text(result.ok ? "\(result.ms) ms" : "失败")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(result.ok ? C.sub : C.danger)
                    Spacer()
                } else if !source.enabled {
                    Text("已停用")
                        .font(.system(size: 11))
                        .foregroundStyle(C.sub)
                }
            }
            if let result {
                Text(result.message)
                    .font(.system(size: 11))
                    .foregroundStyle(result.ok ? C.sub : C.danger)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Text(source.trimmedURL)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(C.sub.opacity(0.8))
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(C.surface.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(C.border.opacity(0.65), lineWidth: 0.8))
        .opacity(source.enabled ? 1 : 0.78)
    }

    private var footerNote: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("说明")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(C.text)
            Text("· 启用后，在「在线搜索 · LX」里聚合声明 search 的源（飞长道 / 欢音 / 素音）；没有 search 的脚本只用于取链。\n· 脚本在本机 JavaScriptCore 里执行，只通过你的网络请求脚本需要的接口；连接测试 = 下载脚本 + 初始化 + 校验 sources（不等于上游音乐接口都可用）。\n· 试听需要把地址 Range 探测到 HTTP 200/206；单个平台失败只显示部分源失败，其它平台保留。\n· 本轮 iOS 只提供 LX 搜索 / 试听；上传云盘仅 PC / Android 已有。")
                .font(.system(size: 11))
                .foregroundStyle(C.sub)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private func runTest(_ source: OnlineSource) {
        guard !testingIDs.contains(source.id) else { return }
        testingIDs.insert(source.id)
        Task { @MainActor in
            let r = await model.testOnlineSource(source)
            results[source.id] = r
            testingIDs.remove(source.id)
        }
    }

    private func runTestAll() {
        guard !testingAll else { return }
        testingAll = true
        results = [:]
        Task { @MainActor in
            let rs = await model.testAllOnlineSources()
            for r in rs { results[r.id] = r }
            testingAll = false
        }
    }
}

// MARK: - Add / edit LX source

struct OnlineSourceEditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: OnlineSource
    @State private var errorText = ""
    @State private var testing = false
    @State private var testResult: OnlineSourceTestResult?
    private let isNew: Bool

    init(source: OnlineSource) {
        _draft = State(initialValue: source)
        isNew = source.id.isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                C.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        GlassCard(padding: 14, corner: 18) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("类型")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(C.sub)
                                HStack(spacing: 8) {
                                    Image(systemName: "doc.text.fill")
                                        .foregroundStyle(C.accent)
                                    Text("LX 音源（.js）")
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(C.text)
                                    Spacer()
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(C.accent)
                                }
                                .padding(.horizontal, 12)
                                .frame(height: 42)
                                .background(C.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                Divider().overlay(C.hairline)
                                field("名称", placeholder: "例如：飞长道", text: $draft.name, keyboard: .default)
                                Divider().overlay(C.hairline)
                                field("脚本地址", placeholder: "https://…/latest.js", text: $draft.baseUrl, keyboard: .URL)
                                Divider().overlay(C.hairline)
                                Toggle(isOn: $draft.enabled) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("启用")
                                            .font(.system(size: 14.5, weight: .medium))
                                            .foregroundStyle(C.text)
                                        Text("只允许用户自己添加；默认不内置任何 LX 源")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(C.sub)
                                    }
                                }
                                .tint(C.accent)
                            }
                        }
                        if let testResult {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: testResult.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(testResult.ok ? C.ok : C.danger)
                                Text(testResult.message)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(testResult.ok ? C.sub : C.danger)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 4)
                        }
                        if !errorText.isEmpty {
                            Text(errorText)
                                .font(.system(size: 12))
                                .foregroundStyle(C.danger)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Button {
                            Haptic.tap()
                            runTest()
                        } label: {
                            HStack(spacing: 6) {
                                if testing { ProgressView().tint(C.accent).scaleEffect(0.75) }
                                Text(testing ? "正在下载并初始化脚本…" : "测试连接")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(C.accent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(C.accentSoft, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(PressScaleStyle(scale: 0.98))
                        .disabled(testing)
                        Text("连接测试会下载脚本、初始化并校验 sources；不会执行搜索或取链。地址应为用户自己的 LX Music 自定义源脚本（.js）。")
                            .font(.system(size: 11))
                            .foregroundStyle(C.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 20)
                }
            }
            .navigationTitle(isNew ? "添加 LX 音源" : "编辑 LX 音源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        Haptic.tap()
                        save()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func field(_ label: String, placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(C.sub)
            TextField(placeholder, text: text)
                .font(.system(size: 14.5, design: .monospaced))
                .foregroundStyle(C.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(keyboard)
                .padding(.horizontal, 11)
                .frame(height: 42)
                .background(C.surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
    }

    private func save() {
        let urlText = draft.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: urlText), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = u.host, !host.isEmpty else {
            errorText = "请填写有效的脚本地址（http:// 或 https://…/latest.js）"
            return
        }
        var s = draft
        s.baseUrl = urlText
        s.name = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.name.isEmpty { s.name = "LX 音源" }
        model.upsertOnlineSource(s)
        dismiss()
    }

    private func runTest() {
        let urlText = draft.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: urlText), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https", u.host != nil else {
            errorText = "请先填写有效的脚本地址"
            return
        }
        errorText = ""
        testing = true
        testResult = nil
        var probe = draft
        probe.baseUrl = urlText
        if probe.name.isEmpty { probe.name = "LX 音源" }
        Task { @MainActor in
            let r = await model.testOnlineSource(probe)
            testResult = r
            testing = false
        }
    }
}
