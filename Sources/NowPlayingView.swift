import SwiftUI

struct NowPlayingView: View {
    @ObservedObject private var player = PlayerManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0

    var body: some View {
        VStack(spacing: 12) {
            header
            songRow
            lyricsArea
            progressArea
            controls
        }
        .padding(.bottom, 18)
    }

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 18, weight: .semibold))
            }
            Spacer()
            Text("正在播放")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Image(systemName: "ellipsis")
                .opacity(0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }

    private var songRow: some View {
        HStack(spacing: 14) {
            cover
            VStack(alignment: .leading, spacing: 4) {
                Text(player.current?.displayTitle ?? "未播放")
                    .font(.headline)
                    .lineLimit(1)
                Text(player.current?.displayArtist ?? "")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
    }

    private var cover: some View {
        Group {
            if let image = player.cover {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.secondary.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var lyricsArea: some View {
        Group {
            if player.lyrics.isEmpty {
                Text(player.isLoading ? "加载中…" : "暂无歌词")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 14) {
                            ForEach(player.lyrics) { line in
                                Text(line.text)
                                    .font(line.id == player.currentLine ? .headline : .subheadline)
                                    .fontWeight(line.id == player.currentLine ? .semibold : .regular)
                                    .foregroundStyle(line.id == player.currentLine ? Color.primary : Color.secondary.opacity(0.65))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .id(line.id)
                            }
                        }
                        .padding(.vertical, 24)
                        .padding(.horizontal, 24)
                    }
                    .onChange(of: player.currentLine) { value in
                        guard value >= 0, value < player.lyrics.count else { return }
                        withAnimation(.easeInOut(duration: 0.25)) {
                            proxy.scrollTo(player.lyrics[value].id, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var progressArea: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { isScrubbing ? scrubValue : player.progress },
                    set: { value in
                        scrubValue = value
                        isScrubbing = true
                    }
                ),
                in: 0...max(player.duration, 1),
                onEditingChanged: { editing in
                    if !editing {
                        player.seek(to: scrubValue)
                        isScrubbing = false
                    }
                }
            )
            HStack {
                Text(timeText(isScrubbing ? scrubValue : player.progress))
                Spacer()
                Text(timeText(player.duration))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 44) {
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 24))
                }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 56))
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 24))
                }
            }
            .buttonStyle(.plain)

            if let error = player.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
    }

    private func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
