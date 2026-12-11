import SwiftUI

struct NowPlayingView: View {
    @ObservedObject private var player = PlayerManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0

    var body: some View {
        VStack(spacing: 22) {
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

            RoundedRectangle(cornerRadius: 18)
                .fill(Color.secondary.opacity(0.12))
                .frame(width: 250, height: 250)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: 76))
                        .foregroundStyle(.secondary)
                }

            VStack(spacing: 6) {
                Text(player.current?.displayTitle ?? "未播放")
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                Text(player.current?.displayArtist ?? "")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            VStack(spacing: 4) {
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

            HStack(spacing: 40) {
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 26))
                }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 62))
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 26))
                }
            }
            .buttonStyle(.plain)

            if let error = player.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            Spacer()
        }
    }

    private func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
