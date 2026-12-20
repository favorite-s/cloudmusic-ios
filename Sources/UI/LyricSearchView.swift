import SwiftUI

/// 对齐 Android 的「选择歌词」：歌曲 / 歌手两行搜索 + 大卡片左右滑（1/N）实时高亮当前播放行
/// + 底部「使用 / 修改」+「没有满意的，我要求歌词」。
struct LyricSearchView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let song: Song

    @State private var titleQuery = ""
    @State private var artistQuery = ""
    @State private var results: [LyricSearchResult] = []
    @State private var isSearching = false
    @State private var searched = false
    @State private var page = 0
    @State private var searchSeq = 0
    @State private var showEditor = false
    @State private var editText = ""
    @State private var editorError = ""
    @State private var didInit = false

    private var targetTitle: String { model.displayTitle(song) }
    private var targetArtist: String { model.displayArtist(song) }
    private var targetDuration: Double { model.currentSong?.id == song.id ? model.duration : 0 }
    private var isCurrentTarget: Bool { model.currentSong?.id == song.id }
    private var offsetSeconds: Double { Double(model.lyricOffsetMs) / 1000.0 }
    private var selectedItem: LyricSearchResult? {
        results.indices.contains(page) ? results[page] : nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                C.bg.ignoresSafeArea()
                VStack(spacing: 10) {
                    searchFields
                    resultHeader
                    Group {
                        if isSearching {
                            searchingView
                        } else if !searched {
                            startHint
                        } else if results.isEmpty {
                            noResultView
                        } else {
                            cardPager
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    bottomActions
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)
            }
            .navigationTitle("选择歌词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            LyricEditorView(song: song, initialText: editText, initialError: editorError,
                            onSaved: { dismiss() })
        }
        .onAppear {
            guard !didInit else { return }
            didInit = true
            titleQuery = targetTitle
            artistQuery = targetArtist == "未知歌手" ? "" : targetArtist
            search()
        }
    }

    // MARK: Search fields

    private var searchFields: some View {
        VStack(spacing: 8) {
            fieldBox("歌曲") {
                TextField("歌名", text: $titleQuery)
                    .font(.system(size: 14.5))
                    .foregroundStyle(C.text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { search() }
            }
            HStack(spacing: 8) {
                fieldBox("歌手") {
                    TextField("歌手（可留空）", text: $artistQuery)
                        .font(.system(size: 14.5))
                        .foregroundStyle(C.text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { search() }
                }
                Button {
                    Haptic.tap()
                    search()
                } label: {
                    Text(isSearching ? "搜…" : "搜索")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 15)
                        .frame(height: 42)
                        .background(C.accent, in: Capsule(style: .continuous))
                }
                .buttonStyle(PressScaleStyle(scale: 0.95))
                .disabled(isSearching)
                .opacity(isSearching ? 0.65 : 1)
            }
        }
    }

    private func fieldBox<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(C.sub)
                .frame(width: 30, alignment: .leading)
            content()
        }
        .padding(.horizontal, 11)
        .frame(height: 42)
        .background(C.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(C.border.opacity(0.8), lineWidth: 0.8))
    }

    // MARK: Header / states

    @ViewBuilder private var resultHeader: some View {
        if !results.isEmpty && !isSearching {
            HStack(spacing: 8) {
                Text("\(page + 1)/\(results.count)")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(C.text)
                    .monospacedDigit()
                Text("左右滑动 · 实时高亮")
                    .font(.system(size: 11.5))
                    .foregroundStyle(C.dim)
                Spacer(minLength: 0)
                Text("按歌名 / 歌手 / 版本 / 时长综合排序")
                    .font(.system(size: 11))
                    .foregroundStyle(C.dim)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
        }
    }

    private var searchingView: some View {
        VStack(spacing: 12) {
            ProgressView().tint(C.accent)
            Text("正在从网易云 / LRCLIB / QQ音乐 / 酷狗 搜索…")
                .font(.system(size: 12.5))
                .foregroundStyle(C.sub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var startHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "text.quote")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(C.dim)
            Text("输入歌名或歌手，点搜索")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(C.text)
            Text("可搜到多个来源的歌词；结果以大卡片左右滑动，实时高亮当前播放行；底部可「使用」或「修改」。")
                .font(.system(size: 12))
                .foregroundStyle(C.sub)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noResultView: some View {
        VStack(spacing: 10) {
            Image(systemName: "text.badge.xmark")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(C.dim)
            Text("没有搜到带时间标签的歌词")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(C.text)
            Text("可以试试只搜歌名，或点下方「我要求歌词」手动粘贴 LRC。")
                .font(.system(size: 12))
                .foregroundStyle(C.sub)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Paged cards (Android-like realtime preview)

    private var cardPager: some View {
        TabView(selection: $page) {
            ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                LyricPreviewCard(item: item, targetTitle: targetTitle,
                                 targetDuration: targetDuration, isCurrentTarget: isCurrentTarget,
                                 offsetSeconds: offsetSeconds, progress: model.progress)
                    .padding(.horizontal, 1)
                    .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Bottom actions

    private var bottomActions: some View {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                Button {
                    Haptic.tap()
                    if let item = selectedItem { use(item) }
                } label: {
                    Text("使用")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(
                            LinearGradient(colors: [C.accent, C.accentDeep],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                }
                .buttonStyle(PressScaleStyle(scale: 0.97))
                .disabled(selectedItem == nil)
                .opacity(selectedItem == nil ? 0.42 : 1)

                Button {
                    Haptic.tap()
                    openEditor(preferSelected: true)
                } label: {
                    Text("修改")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(C.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(C.surface2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(C.border.opacity(0.8), lineWidth: 0.8))
                }
                .buttonStyle(PressScaleStyle(scale: 0.97))
                .disabled(selectedItem == nil && currentLyricText().isEmpty)
                .opacity(selectedItem == nil && currentLyricText().isEmpty ? 0.42 : 1)
            }
            Button {
                Haptic.tap()
                openEditor(preferSelected: false)
            } label: {
                Text("没有满意的，我要求歌词")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(C.sub)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(C.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PressScaleStyle(scale: 0.97))
        }
    }

    // MARK: Actions

    private func search() {
        let title = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = artistQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            model.showToast("先填歌名", isError: true)
            return
        }
        let q = artist.isEmpty ? title : "\(artist) \(title)"
        if DemoSupport.isDemo, ProcessInfo.processInfo.arguments.contains("-uiLyricDemo") {
            // 截图走查：固定结果，不联网，卡片实时高亮仍然走真实 progress。
            isSearching = false
            searched = true
            results = DemoSupport.lyricSearchDemoResults
            page = 0
            return
        }
        searchSeq += 1
        let seq = searchSeq
        isSearching = true
        searched = true
        results = []
        page = 0
        let duration = targetDuration
        Task { @MainActor in
            let res = await LyricProviders.searchAll(query: q, title: title, artist: artist,
                                                     duration: duration)
            guard seq == searchSeq else { return }
            results = res
            page = 0
            isSearching = false
        }
    }

    private func use(_ item: LyricSearchResult) {
        if model.useChosenLyric(song: song, text: item.lyric) {
            Haptic.success()
            dismiss()
        }
    }

    /// 当前已有歌词：设备层（下载 / 导入）优先，其次账号 chosen / 自动缓存。
    private func currentLyricText() -> String {
        if let d = model.deviceLyrics.chosen[song.id]?.text, LyricsLogic.usable(d) { return d }
        if let d = model.deviceLyrics.auto[song.id]?.text, LyricsLogic.usable(d) { return d }
        if let c = model.chosenLyrics[song.id]?.text, LyricsLogic.usable(c) { return c }
        if let c = model.readCachedLyric(song.id), LyricsLogic.usable(c) { return c }
        return ""
    }

    private func openEditor(preferSelected: Bool) {
        let selected = preferSelected ? selectedItem?.lyric : nil
        editText = selected ?? currentLyricText()
        editorError = ""
        showEditor = true
    }
}

// MARK: - Lyric preview card (Android-like live card)

private func lyricSourceColor(_ source: String) -> Color {
    switch source {
    case "网易云": return Color(hex: 0x1DB954)
    case "LRCLIB": return Color(hex: 0x3D8BFF)
    case "QQ音乐": return Color(hex: 0xFFB300)
    default: return Color(hex: 0x9C27B0)
    }
}

private struct LyricPreviewCard: View {
    @EnvironmentObject private var model: AppModel
    let item: LyricSearchResult
    let targetTitle: String
    let targetDuration: Double
    let isCurrentTarget: Bool
    let offsetSeconds: Double
    let progress: Double

    @State private var lines: [LyricLine] = []

    /// 2.3.5：四来源都带真实时长时优先用真实时长；否则退回最后一句时间。
    private var endTime: Double { item.duration ?? item.endTime }
    private var diff: Double {
        guard targetDuration > 1 else { return 0 }
        return abs(endTime - targetDuration)
    }
    private var matchText: String {
        guard targetDuration > 1 else { return "仅预览" }
        if diff <= 2 { return "✓ 时长吻合" }
        return "差 \(Int(diff.rounded()))s"
    }
    private var matchColor: Color {
        guard targetDuration > 1 else { return C.dim }
        return diff <= 8 ? C.ok : C.sub
    }
    private var highlightIndex: Int {
        guard isCurrentTarget, !lines.isEmpty else { return -1 }
        return LyricsLogic.index(at: progress + offsetSeconds, lines: lines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(item.source)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(lyricSourceColor(item.source))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(lyricSourceColor(item.source).opacity(0.13), in: Capsule(style: .continuous))
                Text(item.title.isEmpty ? targetTitle : item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(C.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(matchText)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(matchColor)
                    .lineLimit(1)
                    .fixedSize()
            }
            HStack(spacing: 8) {
                if !item.artist.isEmpty {
                    Text(item.artist)
                        .font(.system(size: 12))
                        .foregroundStyle(C.sub)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(item.duration != nil ? "时长 \(Format.time(item.duration ?? item.endTime))"
                                          : "结尾 \(Format.time(item.endTime))")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(C.sub)
                    .monospacedDigit()
            }
            Divider().overlay(C.border.opacity(0.55))

            // 大卡片实时预览：当前播放行高亮 + 自动滚到中间（0.25s 刷新，足够跟手且不重算整卡）。
            ScrollViewReader { proxy in
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    let at = highlightIndex
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(lines) { line in
                                Text(line.text)
                                    .font(.system(size: 14.5, weight: line.id == at ? .semibold : .regular))
                                    .foregroundStyle(line.id == at ? C.accent : C.text.opacity(0.88))
                                    .lineSpacing(3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(line.id)
                            }
                        }
                        .padding(.vertical, 4)
                        .padding(.trailing, 2)
                    }
                    .onChange(of: at) { newAt in
                        guard newAt >= 0 else { return }
                        withAnimation(.easeInOut(duration: 0.28)) {
                            proxy.scrollTo(newAt, anchor: .center)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(C.surface.opacity(0.94), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(C.border.opacity(0.85), lineWidth: 0.8))
        .onAppear {
            if lines.isEmpty { lines = LyricsLogic.parse(item.lyric) }
        }
        .onChange(of: item.id) { _ in
            lines = LyricsLogic.parse(item.lyric)
        }
    }
}

// MARK: - Manual lyric editor

struct LyricEditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let song: Song
    @State var initialText: String
    @State var initialError: String
    var onSaved: (() -> Void)? = nil

    @State private var text = ""
    @State private var errorMessage = ""
    @State private var didInit = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("直接粘贴或修改带时间标签的 LRC，例如 [00:12.34]歌词。保存后立即使用；云盘歌曲会随收藏名单同步，已下载 / 本机导入歌曲保存在本机设备层（并更新同名 .lrc）。")
                    .font(.system(size: 12))
                    .foregroundStyle(C.sub)
                    .lineSpacing(3)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(C.danger)
                        .padding(.horizontal, 16)
                }
                TextEditor(text: $text)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(C.text)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(C.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(C.border.opacity(0.8), lineWidth: 0.8))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            .background(C.bg.ignoresSafeArea())
            .navigationTitle("修改歌词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存并使用") { save() }
                        .fontWeight(.semibold)
                }
            }
        }
        .onAppear {
            guard !didInit else { return }
            didInit = true
            text = initialText
            errorMessage = initialError
        }
    }

    private func save() {
        if model.useChosenLyric(song: song, text: text) {
            Haptic.success()
            onSaved?()
            dismiss()
        } else {
            errorMessage = "歌词需要带时间标签，例如 [00:12.00]歌词，且至少两行"
        }
    }
}
