import SwiftUI

struct LibraryView: View {
    @ObservedObject private var session = SessionStore.shared
    @ObservedObject private var library = LibraryStore.shared
    @ObservedObject private var player = PlayerManager.shared

    @State private var query = ""
    @State private var showPlayer = false
    @State private var showLogin = false

    private var filtered: [Song] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return library.songs }
        return library.songs.filter { song in
            song.displayTitle.localizedCaseInsensitiveContains(text)
                || song.displayArtist.localizedCaseInsensitiveContains(text)
                || song.fileName.localizedCaseInsensitiveContains(text)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if library.isScanning {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(library.status).font(.footnote)
                            }
                            Text("已扫描 \(library.scannedFolders) 个目录")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    if filtered.isEmpty {
                        Text(library.status.isEmpty ? "点右上角刷新开始扫描" : library.status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(filtered) { song in
                        Button {
                            player.play(song: song, playlist: filtered)
                            showPlayer = true
                        } label: {
                            SongRow(song: song, isCurrent: player.current?.id == song.id)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("共 \(filtered.count) 首")
                }

                Section {
                    Text(DebugServer.shared.address)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } header: {
                    Text("调试地址（电脑连同一 Wi-Fi 可读状态）")
                }
            }
            .listStyle(.plain)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜歌名、歌手")
            .navigationTitle("曲库")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showLogin = true
                    } label: {
                        Image(systemName: "person.crop.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { @MainActor in
                            await library.scan()
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(library.isScanning)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if player.current != nil {
                    MiniPlayerView(showPlayer: $showPlayer)
                }
            }
            .sheet(isPresented: $showPlayer) {
                NowPlayingView()
            }
            .sheet(isPresented: $showLogin) {
                LoginScreen { success in
                    if success {
                        Task { @MainActor in
                            await library.scan()
                        }
                    }
                }
            }
            .task {
                if library.songs.isEmpty {
                    await library.scan()
                }
            }
        }
    }
}

private struct SongRow: View {
    let song: Song
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isCurrent ? Color.accentColor : Color.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.displayTitle)
                    .font(.body)
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                Text(song.displayArtist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }
}

private struct MiniPlayerView: View {
    @ObservedObject private var player = PlayerManager.shared
    @Binding var showPlayer: Bool

    var body: some View {
        HStack(spacing: 12) {
            Button {
                showPlayer = true
            } label: {
                HStack(spacing: 10) {
                    Group {
                        if let image = player.cover {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            ZStack {
                                Color.secondary.opacity(0.12)
                                Image(systemName: "music.note")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.current?.displayTitle ?? "未播放")
                            .font(.subheadline)
                            .lineLimit(1)
                        Text(player.current?.displayArtist ?? "")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                player.toggle()
            } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 30))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }
}
