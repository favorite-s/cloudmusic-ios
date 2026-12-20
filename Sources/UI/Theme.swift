import SwiftUI
import UIKit

// MARK: - Palette

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                  green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                  blue: CGFloat(hex & 0xFF) / 255.0,
                  alpha: alpha)
    }
}

/// 自适应深浅色的设计色板（跟随系统 / 设置里的外观）。
enum C {
    private static func dyn(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    static let bg = dyn(0x090A0D, 0xF2F3F6)
    static let bgElevated = dyn(0x101217, 0xFFFFFF)
    static let surface = dyn(0x15171D, 0xFFFFFF)
    static let surface2 = dyn(0x1F222A, 0xE9EBF0)
    static let surface3 = dyn(0x2A2E38, 0xDDE0E7)
    static let text = dyn(0xF4F5F7, 0x101216)
    static let sub = dyn(0x9AA2AF, 0x646B78)
    static let dim = dyn(0x656C78, 0x9BA2AD)
    static let border = dyn(0x2A2E37, 0xE1E4EA)
    static let hairline = dyn(0x23262E, 0xE8EAEF)

    static let accent = Color(hex: 0x0A84FF)
    static let accentDeep = Color(hex: 0x0066D6)
    static let accentSoft = Color(hex: 0x0A84FF).opacity(0.14)
    static let heart = Color(hex: 0xFF375F)
    static let danger = Color(hex: 0xFF453A)
    static let ok = Color(hex: 0x32D74B)
    static let green = Color(hex: 0x1DB954)
    static let purple = Color(hex: 0x8E6CFF)
    static let amber = Color(hex: 0xFFB300)

    static let defaultTint = Color(hex: 0x2B5BFF)
}

enum LyricPalette {
    static let darkHex: [UInt32] = [0x1DB954, 0xFF4D6D, 0x3D8BFF, 0xFFB300, 0x9C27B0, 0xFFFFFF]
    static let lightHex: [UInt32] = [0x12833B, 0xD92B47, 0x1F6BD8, 0xC77F00, 0x7B1FA2, 0x111111]

    static func color(index: Int, scheme: ColorScheme) -> Color {
        let arr = scheme == .dark ? darkHex : lightHex
        return Color(hex: arr[max(0, min(arr.count - 1, index))])
    }

    static func swatch(index: Int, scheme: ColorScheme) -> Color {
        let arr = scheme == .dark ? darkHex : lightHex
        return Color(hex: arr[max(0, min(arr.count - 1, index))])
    }
}

extension UIImage {
    /// 取 1x1 缩略图的平均色作为正在播放页的环境色。
    var dominantTint: Color {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1))
        let tiny = renderer.image { _ in
            self.draw(in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        guard let cg = tiny.cgImage, let data = cg.dataProvider?.data,
              let ptr = CFDataGetBytePtr(data) else { return C.defaultTint }
        let r = Double(ptr[0]) / 255.0
        let g = Double(ptr[1]) / 255.0
        let b = Double(ptr[2]) / 255.0
        let mx = max(r, g, b)
        let mn = min(r, g, b)
        let sat = mx > 0 ? (mx - mn) / mx : 0
        if sat < 0.18 || mx < 0.22 {
            return C.defaultTint
        }
        return Color(.sRGB, red: min(1, r * 0.92 + 0.06),
                     green: min(1, g * 0.92 + 0.06),
                     blue: min(1, b * 0.92 + 0.06), opacity: 1)
    }
}

enum Haptic {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Common backgrounds / buttons

struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            C.bg
            RadialGradient(colors: [C.accent.opacity(scheme == .dark ? 0.14 : 0.08), .clear],
                           center: .topLeading, startRadius: 10, endRadius: 460)
            RadialGradient(colors: [C.purple.opacity(scheme == .dark ? 0.10 : 0.06), .clear],
                           center: .bottomTrailing, startRadius: 10, endRadius: 520)
        }
        .ignoresSafeArea()
    }
}

struct PressScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct GlassCard<Content: View>: View {
    private let padding: CGFloat
    private let corner: CGFloat
    private let content: Content

    init(padding: CGFloat = 16, corner: CGFloat = 22, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.corner = corner
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(C.surface.opacity(0.94))
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(C.border.opacity(0.8), lineWidth: 0.8)
            )
    }
}

struct CircleIconButton: View {
    let systemName: String
    var size: CGFloat = 40
    var iconSize: CGFloat = 16
    var tint: Color = C.text
    var bg: Color = C.surface2
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(bg.opacity(0.94), in: Circle())
                .overlay(Circle().stroke(C.border.opacity(0.72), lineWidth: 0.8))
        }
        .buttonStyle(PressScaleStyle())
    }
}

struct PillButton: View {
    let title: String
    var icon: String? = nil
    var filled: Bool = true
    var tint: Color = C.accent
    var textColor: Color? = nil
    var fontSize: CGFloat = 14
    var horizontal: CGFloat = 14
    var vertical: CGFloat = 9
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon).font(.system(size: fontSize - 1, weight: .semibold))
                }
                Text(title).font(.system(size: fontSize, weight: .semibold))
            }
            .foregroundStyle(textColor ?? (filled ? Color.white : C.text))
            .padding(.horizontal, horizontal)
            .padding(.vertical, vertical)
            .background(
                Capsule(style: .continuous)
                    .fill(filled ? tint : C.surface2.opacity(0.92))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(filled ? Color.clear : C.border.opacity(0.8), lineWidth: 0.8)
            )
        }
        .buttonStyle(PressScaleStyle())
    }
}

// MARK: - Artwork

struct SongCover: View {
    let song: Song
    var size: CGFloat = 46
    var corner: CGFloat = 10
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(colors: [C.accent.opacity(0.55), C.purple.opacity(0.55)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.34, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.86))
                    )
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 0.6)
        )
        .task(id: song.id) {
            if let cached = CoverStore.shared.cached(song) {
                image = cached
                return
            }
            image = nil
            let loaded = await CoverStore.shared.load(song)
            if !Task.isCancelled { image = loaded }
        }
    }
}

// MARK: - Karaoke text

struct KaraokeText: View {
    let text: String
    let progress: Double
    let active: Color
    let base: Color
    let font: Font
    var lineLimit: Int = 2

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(base)
            .lineLimit(lineLimit)
            .multilineTextAlignment(.center)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Text(text)
                        .font(font)
                        .foregroundStyle(active)
                        .lineLimit(lineLimit)
                        .multilineTextAlignment(.center)
                        .frame(width: geo.size.width, alignment: .center)
                        .mask(alignment: .leading) {
                            Rectangle()
                                .frame(width: max(0, min(1, progress)) * geo.size.width,
                                       height: geo.size.height)
                        }
                }
            }
    }
}

// MARK: - Seek bar

struct PlayerSeekBar: View {
    let progress: Double
    let duration: Double
    let onSeek: (Double) -> Void
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0

    private var displayed: Double { isScrubbing ? scrubValue : progress }
    private var range: Double { max(duration, 1) }

    var body: some View {
        // 对齐 Android 播放页：进度条在左、时间在右（“当前/总长” 一行），不再单独占两行。
        HStack(spacing: 8) {
            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let frac = min(max(displayed / range, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(C.dim.opacity(0.34)).frame(height: 3)
                    Capsule().fill(C.accent).frame(width: w * frac, height: 3)
                    Circle()
                        .fill(C.text)
                        .frame(width: isScrubbing ? 16 : 13, height: isScrubbing ? 16 : 13)
                        .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                        .offset(x: min(max(w * frac - (isScrubbing ? 8 : 6.5), 0), max(0, w - 16)))
                        .animation(.easeOut(duration: 0.12), value: isScrubbing)
                }
                .frame(width: w, height: 24)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard duration > 0 else { return }
                            isScrubbing = true
                            let f = min(max(value.location.x / w, 0), 1)
                            scrubValue = f * duration
                        }
                        .onEnded { value in
                            guard duration > 0 else { return }
                            let f = min(max(value.location.x / w, 0), 1)
                            let target = f * duration
                            scrubValue = target
                            isScrubbing = false
                            onSeek(target)
                        }
                )
            }
            .frame(height: 24)

            Text("\(Format.time(displayed))/\(Format.time(duration))")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(C.sub)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
    }
}

// MARK: - Buttons used in lists & player

struct HeartButton: View {
    @EnvironmentObject private var model: AppModel
    let song: Song
    var iconSize: CGFloat = 21
    var showBackground: Bool = false
    var backgroundDiameter: CGFloat = 34
    @State private var pulse = false

    var body: some View {
        Button {
            Haptic.tap()
            withAnimation(.spring(response: 0.24, dampingFraction: 0.48)) { pulse = true }
            model.toggleFavorite(song)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 160_000_000)
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { pulse = false }
            }
        } label: {
            Image(systemName: model.isFavorite(song) ? "heart.fill" : "heart")
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(model.isFavorite(song) ? C.heart : C.sub)
                .scaleEffect(pulse ? 1.38 : 1)
                .frame(width: showBackground ? backgroundDiameter : 32, height: showBackground ? backgroundDiameter : 32)
                .background(showBackground ? AnyShapeStyle(C.surface2.opacity(0.92)) : AnyShapeStyle(Color.clear), in: Circle())
                .overlay(showBackground ? AnyView(Circle().stroke(C.border.opacity(0.7), lineWidth: 0.8)) : AnyView(EmptyView()))
        }
        .buttonStyle(.plain)
    }
}

struct DownloadButton: View {
    @EnvironmentObject private var model: AppModel
    let song: Song
    var iconSize: CGFloat = 20

    var body: some View {
        let rec = model.downloadRecord(for: song.id)
        Button {
            Haptic.tap()
            model.handleDownloadButton(song)
        } label: {
            ZStack {
                if let rec, rec.state == .downloading || rec.state == .queued {
                    let frac = rec.size > 0 ? min(1.0, max(0.03, Double(rec.received) / Double(rec.size))) : 0.03
                    Circle().stroke(C.sub.opacity(0.25), lineWidth: 2)
                        .frame(width: iconSize, height: iconSize)
                    Circle().trim(from: 0, to: frac)
                        .stroke(C.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: iconSize, height: iconSize)
                    Image(systemName: "pause.fill")
                        .font(.system(size: iconSize * 0.34, weight: .bold))
                        .foregroundStyle(C.accent)
                } else {
                    Image(systemName: iconName(rec))
                        .font(.system(size: iconSize, weight: .regular))
                        .foregroundStyle(iconColor(rec))
                }
            }
            .frame(width: 34, height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func iconName(_ rec: DownloadRecord?) -> String {
        guard let rec else { return "arrow.down.circle" }
        switch rec.state {
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.circle"
        case .paused: return "arrow.down.circle"
        case .downloading, .queued: return "arrow.down.circle"
        }
    }

    private func iconColor(_ rec: DownloadRecord?) -> Color {
        guard let rec else { return C.sub }
        switch rec.state {
        case .done: return C.accent
        case .failed: return C.danger
        case .paused: return C.accent
        case .downloading, .queued: return C.accent
        }
    }
}

// MARK: - Empty / toast

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(C.surface2.opacity(0.7)).frame(width: 76, height: 76)
                Image(systemName: icon)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(C.sub)
            }
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(C.text)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(C.sub)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: 280)
            if let actionTitle, let action {
                PillButton(title: actionTitle, icon: "arrow.triangle.2.circlepath", action: action)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .padding(.horizontal, 24)
    }
}

struct ToastView: View {
    let toast: ToastMessage
    var onTap: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(toast.isError ? C.amber : C.ok)
            Text(toast.text)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(C.text)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
        .background(C.surface.opacity(0.7), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).stroke(C.border.opacity(0.9), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
        .padding(.horizontal, 24)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

struct BrowseHint: View {
    let text: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle").font(.system(size: 11))
            Text(text).font(.system(size: 12)).lineSpacing(2)
        }
        .foregroundStyle(C.dim)
        .padding(.horizontal, 20)
    }
}
