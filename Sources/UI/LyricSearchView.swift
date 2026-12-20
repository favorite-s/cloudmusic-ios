import SwiftUI

struct LyricSearchView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let song: Song

    @State private var query = ""
    @State private var results: [LyricSearchResult] = []
    @State private var isSearching = false
    @State private var searched = false
    @State private var expandedID: UUID?
    @State private var showEditor = false
    @State private var editText = ""
    @State private var editorError = ""
    @State private var didInit = false

    private var targetTitle: String { model.displayTitle(song) }
    private var targetArtist: String { model.displayArtist(song) }
    private var targetDuration: Double { model.currentSong?.id == song.id ? model.duration : 0 }

    var body: some View {
        NavigationStack {
            ZStack {
                C.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        targetCard
                        searchBar
                        if isSearching {
                            searchingView
                        } else if !searched {
                            startHint
                        } else if results.isEmpty {
                            noResultView
                        } else {
                            resultList
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("选择歌词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("编辑歌词") {
                        openEditor()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            LyricEditorView(song: song, initialText: editText, initialError: editorError)
        }
        .onAppear {
            guard !didInit else { return }
            didInit = true
            let artist = targetArtist
            if artist == "未知歌手" || artist.isEmpty {
                query = targetTitle
            } else {
                query = "\(artist) \(targetTitle)"
            }
            if !query.isEmpty { search() }
        }
    }

    private var targetCard: some View {
        HStack(spacing: 12) {
            SongCover(song: song, size: 48, corner: 11)
            VStack(alignment: .leading, spacing: 3) {
                Text("正在为这首选歌词")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(C.sub)
                Text(targetTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(C.text)
                    .lineLimit(1)
                Text("\(targetArtist)\(targetDuration > 1 ? " · \(Format.time(targetDuration))" : "")")
                    .font(.system(size: 12))
                    .foregroundStyle(C.sub)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.chosenLyrics[song.id] != nil {
                Text("已自定义")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(C.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(C.accent.opacity(0.13), in: Capsule(style: .continuous))
            }
        }
        .padding(12)
        .background(C.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(C.border.opacity(0.8), lineWidth: 0.8))
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(C.sub)
            TextField("歌名 / 歌手", text: $query)
                .font(.system(size: 14.5))
                .foregroundStyle(C.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { search() }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(C.sub.opacity(0.8))
                }
                .buttonStyle(.plain)
            }
            Button {
                Haptic.tap()
                search()
            } label: {
                Text(isSearching ? "搜…" : "搜索")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(C.accent, in: Capsule(style: .continuous))
            }
            .buttonStyle(PressScaleStyle(scale: 0.95))
            .disabled(isSearching)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 44)
        .background(C.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(C.border.opacity(0.8), lineWidth: 0.8))
    }

    private var searchingView: some View {
        VStack(spacing: 12) {
            ProgressView().tint(C.accent)
            Text("正在从网易云 / LRCLIB / QQ音乐 / 酷狗 搜索…")
                .font(.system(size: 12.5))
                .foregroundStyle(C.sub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }

    private var startHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "text.quote")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(C.dim)
            Text("输入歌名或歌手，点搜索")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(C.text)
            Text("可搜到多个来源的歌词；也可以点右上角「编辑歌词」手动粘贴或修改 LRC。")
                .font(.system(size: 12))
                .foregroundStyle(C.sub)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }

    private var noResultView: some View {
        VStack(spacing: 10) {
            Image(systemName: "text.badge.xmark")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(C.dim)
            Text("没有搜到带时间标签的歌词")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(C.text)
            Text("可以试试只搜歌名，或者点右上角「编辑歌词」手动粘贴 LRC。")
                .font(.system(size: 12))
                .foregroundStyle(C.sub)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }

    private var resultList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("找到 \(results.count) 个版本")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(C.sub)
                Spacer()
                Text("按时长接近度排序")
                    .font(.system(size: 11))
                    .foregroundStyle(C.dim)
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)

            ForEach(results) { item in
                resultCard(item)
            }
        }
    }

    private func resultCard(_ item: LyricSearchResult) -> some View {
        let expanded = expandedID == item.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(item.source)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(sourceColor(item.source))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(sourceColor(item.source).opacity(0.13), in: Capsule(style: .continuous))
                Text(item.title.isEmpty ? targetTitle : item.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(C.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text("结尾 \(Format.time(item.endTime))")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(durationDiff(item) <= 8 && targetDuration > 1 ? C.ok : C.dim)
                    .monospacedDigit()
            }
            if !item.artist.isEmpty {
                Text(item.artist)
                    .font(.system(size: 12))
                    .foregroundStyle(C.sub)
                    .lineLimit(1)
            }
            Text(LyricsLogic.preview(item.lyric, lineLimit: expanded ? 12 : 3))
                .font(.system(size: 12.5))
                .foregroundStyle(C.sub)
                .lineSpacing(3)
                .lineLimit(expanded ? 14 : 3)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expandedID = expanded ? nil : item.id
                    }
                } label: {
                    Text(expanded ? "收起" : "查看完整歌词")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(C.sub)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(C.surface2.opacity(0.8), in: Capsule(style: .continuous))
                }
                .buttonStyle(PressScaleStyle(scale: 0.96))
                Spacer()
                PillButton(title: "使用这版", icon: "checkmark", fontSize: 12.5,
                           horizontal: 12, vertical: 8) {
                    use(item)
                }
            }
        }
        .padding(12)
        .background(C.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(expanded ? C.accent.opacity(0.6) : C.border.opacity(0.8), lineWidth: expanded ? 1.1 : 0.8))
    }

    private func sourceColor(_ source: String) -> Color {
        switch source {
        case "网易云": return Color(hex: 0x1DB954)
        case "LRCLIB": return Color(hex: 0x3D8BFF)
        case "QQ音乐": return Color(hex: 0xFFB300)
        default: return Color(hex: 0x9C27B0)
        }
    }

    private func durationDiff(_ item: LyricSearchResult) -> Double {
        guard targetDuration > 1 else { return 0 }
        return abs((item.duration ?? item.endTime) - targetDuration)
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearching = true
        searched = true
        results = []
        expandedID = nil
        Task { @MainActor in
            let res = await LyricProviders.searchAll(query: q, title: targetTitle,
                                                     artist: targetArtist == "未知歌手" ? "" : targetArtist,
                                                     duration: targetDuration)
            results = res
            isSearching = false
        }
    }

    private func use(_ item: LyricSearchResult) {
        if model.useChosenLyric(song: song, text: item.lyric) {
            Haptic.success()
            dismiss()
        }
    }

    private func openEditor() {
        let current = model.chosenLyrics[song.id]?.text
            ?? model.readCachedLyric(song.id)
            ?? results.first(where: { $0.id == expandedID })?.lyric
            ?? ""
        editText = current
        editorError = ""
        showEditor = true
    }
}

struct LyricEditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let song: Song
    @State var initialText: String
    @State var initialError: String

    @State private var text = ""
    @State private var errorMessage = ""
    @State private var didInit = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("直接粘贴或修改带时间标签的 LRC，例如 [00:12.34]歌词。保存后会立即使用，并随收藏名单同步到手机 / 电脑。")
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
            dismiss()
        } else {
            errorMessage = "歌词需要带时间标签，例如 [00:12.00]歌词，且至少两行"
        }
    }
}
