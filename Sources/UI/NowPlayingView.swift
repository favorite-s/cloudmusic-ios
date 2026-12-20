import SwiftUI
import Combine
import UIKit

struct NowPlayingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    private var lyricColor: Color {
        LyricPalette.color(index: model.settings.lyricColorIndex, scheme: scheme)
    }

    private var offsetSeconds: Double { Double(model.lyricOffsetMs) / 1000.0 }

    var body: some View {
        ZStack {
            NowPlayingBackground(tint: model.currentCoverTint, scheme: scheme)
                .ignoresSafeArea()

            if let song = model.currentSong {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        topBar(song: song)
                        if model.isLyricsPage {
                            lyricsPage
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            coverPage(song: song, geo: geo)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        bottomPanel(song: song)
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
        .onAppear {
            model.updateNowPlayingInfo()
        }
    }

    // MARK: - Top bar

    private func topBar(song: Song) -> some View {
        ZStack {
            HStack {
                CircleIconButton(systemName: "chevron.down", size: 40, iconSize: 15) {
                    Haptic.tap()
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) {
                        model.dismissPlayer()
                    }
                }
                Spacer()
                Button {
                    Haptic.tap()
                    withAnimation(.easeInOut(duration: 0.26)) {
                        model.isLyricsPage.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: model.isLyricsPage ? "photo" : "text.alignleft")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(model.isLyricsPage ? "封面" : "歌词")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(C.text)
                    .padding(.horizontal, 11)
                    .frame(height: 36)
                    .background(C.surface2.opacity(0.9), in: Capsule(style: .continuous))
                    .overlay(Capsule(style: .continuous).stroke(C.border.opacity(0.8), lineWidth: 0.8))
                }
                .buttonStyle(PressScaleStyle(scale: 0.95))
            }
            VStack(spacing: 2) {
                Text("正在播放")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(C.sub)
                Text(model.displayTitle(song))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(C.text.opacity(0.86))
                    .lineLimit(1)
                    .frame(maxWidth: 158)
            }
        }
        .frame(height: 46)
        .padding(.top, 2)
    }

    // MARK: - Cover page

    private func coverPage(song: Song, geo: GeometryProxy) -> some View {
        let coverSize = min(geo.size.width - 46, max(196, geo.size.height * 0.37))
        return VStack(spacing: 0) {
            Spacer(minLength: 2)
            SpinningDisc(image: model.currentCover, isPlaying: model.isPlaying)
                .frame(width: coverSize, height: coverSize)
                .contentShape(Circle())
                .onTapGesture {
                    Haptic.tap()
                    withAnimation(.easeInOut(duration: 0.26)) { model.isLyricsPage = true }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24)
                        .onEnded { value in
                            if value.translation.height < -36 {
                                Haptic.tap()
                                withAnimation(.easeInOut(duration: 0.26)) { model.isLyricsPage = true }
                            }
                        }
                )
                .padding(.top, 4)

            Text(model.displayTitle(song))
                .font(.system(size: 25, weight: .bold))
                .foregroundStyle(C.text)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .multilineTextAlignment(.center)
                .padding(.top, 14)

            HStack(spacing: 5) {
                Text(model.displayArtist(song))
                Text("·")
                Text(Format.size(song.size))
            }
            .font(.system(size: 13))
            .foregroundStyle(C.sub)
            .lineLimit(1)
            .padding(.top, 5)

            collapsedLyrics
                .frame(maxWidth: .infinity, minHeight: 58, maxHeight: 72, alignment: .center)
                .padding(.top, 8)
                .padding(.horizontal, 6)

            Spacer(minLength: 6)
        }
    }

    @ViewBuilder private var collapsedLyrics: some View {
        if !model.lyrics.isEmpty {
            let time = model.progress + offsetSeconds
            let pair = LyricsLogic.currentAndNext(lines: model.lyrics, at: time)
            VStack(spacing: 7) {
                if let cur = pair.current {
                    let idx = model.currentLine
                    let sweep = LyricsLogic.sweepProgress(at: time, index: idx,
                                                          lines: model.lyrics, duration: model.duration)
                    KaraokeText(text: cur.text, progress: sweep,
                                active: lyricColor, base: C.sub.opacity(0.7),
                                font: .system(size: 21, weight: .semibold), lineLimit: 1)
                        .minimumScaleFactor(0.76)
                        .frame(maxWidth: .infinity)
                    if let next = pair.next {
                        Text(next.text)
                            .font(.system(size: 15))
                            .foregroundStyle(C.sub)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                } else if let first = pair.next {
                    Text(first.text)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(C.sub)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if model.lyrics.count > 1 {
                        Text(model.lyrics[1].text)
                            .font(.system(size: 15))
                            .foregroundStyle(C.dim)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
        } else if model.lyricsLoading {
            HStack(spacing: 7) {
                ProgressView().scaleEffect(0.7).tint(C.sub)
                Text("歌词加载中…")
                    .font(.system(size: 13.5))
                    .foregroundStyle(C.sub)
            }
        } else {
            Text(model.lyricsMessage.isEmpty ? "暂无歌词 · 点「换歌词」搜索" : model.lyricsMessage)
                .font(.system(size: 13.5))
                .foregroundStyle(C.sub)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Lyrics page

    private var lyricsPage: some View {
        ZStack {
            if model.lyrics.isEmpty {
                VStack(spacing: 14) {
                    if model.lyricsLoading {
                        ProgressView().tint(C.accent)
                        Text("正在为你匹配歌词…")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(C.sub)
                    } else {
                        Image(systemName: "text.quote")
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(C.dim)
                        Text("还没有歌词")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(C.text)
                        Text(model.lyricsMessage.isEmpty ? "可以点「换歌词」搜索其他版本，或手动编辑歌词。" : model.lyricsMessage)
                            .font(.system(size: 13))
                            .foregroundStyle(C.sub)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .frame(maxWidth: 260)
                        PillButton(title: "换歌词", icon: "text.alignleft") {
                            Haptic.tap()
                            model.openLyricSearch()
                        }
                        .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                lyricsScroll
            }
        }
        .onTapGesture {
            // 点空白处（不吞歌词行点击；行是 Button）不做操作
        }
    }

    private var lyricsScroll: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 13) {
                        Color.clear.frame(height: max(30, geo.size.height * 0.32))
                        ForEach(model.lyrics) { line in
                            LyricRowView(line: line,
                                         isCurrent: line.id == model.currentLine,
                                         isPast: model.currentLine >= 0 && line.id < model.currentLine,
                                         sweep: sweepFor(line),
                                         activeColor: lyricColor)
                                .id(line.id)
                                .onTapGesture {
                                    Haptic.tap()
                                    model.seek(to: max(0, line.time - offsetSeconds), resumeIfPaused: false)
                                }
                        }
                        Color.clear.frame(height: max(30, geo.size.height * 0.42))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
                }
                .mask(
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.10),
                        .init(color: .black, location: 0.88),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                )
                .onAppear {
                    scrollToCurrent(proxy, animated: false)
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 40_000_000)
                        scrollToCurrent(proxy, animated: false)
                        try? await Task.sleep(nanoseconds: 120_000_000)
                        scrollToCurrent(proxy, animated: false)
                    }
                }
                .onChange(of: model.currentLine) { _ in
                    scrollToCurrent(proxy, animated: true)
                }
                .onChange(of: model.lyrics.count) { _ in
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 50_000_000)
                        scrollToCurrent(proxy, animated: false)
                    }
                }
            }
        }
    }

    private func sweepFor(_ line: LyricLine) -> Double {
        guard line.id == model.currentLine else { return 0 }
        let time = model.progress + offsetSeconds
        return LyricsLogic.sweepProgress(at: time, index: line.id, lines: model.lyrics, duration: model.duration)
    }

    private func scrollToCurrent(_ proxy: ScrollViewProxy, animated: Bool) {
        let target: Int?
        if model.currentLine >= 0, model.currentLine < model.lyrics.count {
            target = model.lyrics[model.currentLine].id
        } else {
            target = model.lyrics.first?.id
        }
        guard let target else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.34)) {
                proxy.scrollTo(target, anchor: .center)
            }
        } else {
            proxy.scrollTo(target, anchor: .center)
        }
    }

    // MARK: - Bottom panel

    private func bottomPanel(song: Song) -> some View {
        VStack(spacing: 9) {
            PlayerSeekBar(progress: model.progress, duration: model.duration) { target in
                Haptic.tap()
                model.seek(to: target) // 暂停时提交进度会直接播放
            }

            offsetRow

            toolsRow(song: song)

            colorRow

            controlsRow(song: song)
                .padding(.top, 1)
        }
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private var offsetRow: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            offsetPill("歌词 -0.5s") { model.adjustLyricOffset(deltaMs: -500) }
            Button {
                if model.lyricOffsetMs != 0 {
                    Haptic.tap()
                    model.resetLyricOffset()
                }
            } label: {
                Text(offsetLabel)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(model.lyricOffsetMs == 0 ? C.dim : lyricColor)
                    .monospacedDigit()
                    .frame(minWidth: 56)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.lyricOffsetMs == 0 ? "歌词偏移 0" : "歌词偏移 \(offsetLabel)，点按归零")
            offsetPill("歌词 +0.5s") { model.adjustLyricOffset(deltaMs: 500) }
            Spacer(minLength: 0)
        }
    }

    private var offsetLabel: String {
        if model.lyricOffsetMs == 0 { return "偏移 0.0s" }
        return String(format: "偏移 %+.1fs", offsetSeconds)
    }

    private func offsetPill(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(C.sub)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(C.surface2.opacity(0.82), in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).stroke(C.border.opacity(0.6), lineWidth: 0.6))
        }
        .buttonStyle(PressScaleStyle(scale: 0.95))
    }

    private func toolsRow(song: Song) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Button {
                Haptic.tap()
                model.openLyricSearch()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "text.alignleft").font(.system(size: 12, weight: .semibold))
                    Text("换歌词").font(.system(size: 12.5, weight: .medium))
                }
                .foregroundStyle(C.sub)
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.95))

            Text("·").foregroundStyle(C.dim).padding(.horizontal, 14)

            Button {
                Haptic.tap()
                model.handleDownloadButton(song)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: downloadIcon(song)).font(.system(size: 12, weight: .semibold))
                    Text(downloadTitle(song)).font(.system(size: 12.5, weight: .medium))
                }
                .foregroundStyle(model.isDownloaded(song) ? C.ok : C.sub)
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.95))

            Spacer(minLength: 0)
        }
    }

    private func downloadTitle(_ song: Song) -> String {
        guard let rec = model.downloadRecord(for: song.id) else { return "下载" }
        switch rec.state {
        case .done: return "已下载"
        case .downloading, .queued:
            let pct = rec.size > 0 ? Int(Double(rec.received) / Double(rec.size) * 100) : 0
            return "下载中 \(pct)%"
        case .paused: return "继续下载"
        case .failed: return "重试下载"
        }
    }

    private func downloadIcon(_ song: Song) -> String {
        guard let rec = model.downloadRecord(for: song.id) else { return "arrow.down.circle" }
        switch rec.state {
        case .done: return "checkmark.circle.fill"
        case .downloading, .queued: return "arrow.down.circle"
        case .paused: return "arrow.down.circle"
        case .failed: return "exclamationmark.circle"
        }
    }

    private var colorRow: some View {
        HStack(spacing: 15) {
            ForEach(0..<6, id: \.self) { idx in
                let selected = model.settings.lyricColorIndex == idx
                Button {
                    Haptic.tap()
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.72)) {
                        model.setLyricColor(idx)
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(LyricPalette.swatch(index: idx, scheme: scheme))
                            .frame(width: 15, height: 15)
                        if selected {
                            Circle()
                                .stroke(C.text.opacity(0.9), lineWidth: 1.8)
                                .frame(width: 24, height: 24)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("歌词颜色 \(idx + 1)")
            }
        }
        .padding(.top, 1)
    }

    private func controlsRow(song: Song) -> some View {
        HStack(spacing: 0) {
            Button {
                Haptic.tap()
                model.cyclePlayMode()
            } label: {
                Image(systemName: modeIcon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(model.playMode == .order ? C.text.opacity(0.82) : C.accent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("播放模式：\(model.playModeName)")

            Button {
                Haptic.tap()
                model.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(C.text)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())

            Button {
                Haptic.tap()
                model.togglePlay()
            } label: {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [C.accent, C.accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 68, height: 68)
                        .shadow(color: C.accent.opacity(0.48), radius: 16, y: 7)
                    Circle()
                        .stroke(Color.white.opacity(0.18), lineWidth: 0.8)
                        .frame(width: 68, height: 68)
                    if model.isPreparing {
                        ProgressView().tint(.white).scaleEffect(0.95)
                    } else {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: model.isPlaying ? 0 : 2.5)
                    }
                }
                .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.92))
            .disabled(model.isPreparing)

            Button {
                Haptic.tap()
                model.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(C.text)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())

            HeartButton(song: song, iconSize: 24)
                .frame(maxWidth: .infinity, minHeight: 54)
        }
    }

    private var modeIcon: String {
        switch model.playMode {
        case .order: return "repeat"
        case .shuffle: return "shuffle"
        case .one: return "repeat.1"
        }
    }
}

// MARK: - Background + spinning cover

struct NowPlayingBackground: View {
    let tint: Color
    let scheme: ColorScheme

    var body: some View {
        ZStack {
            C.bg
            RadialGradient(colors: [
                tint.opacity(scheme == .dark ? 0.62 : 0.34),
                tint.opacity(scheme == .dark ? 0.26 : 0.14),
                .clear
            ], center: .top, startRadius: 10, endRadius: 560)
            LinearGradient(colors: [
                Color.clear,
                C.bg.opacity(scheme == .dark ? 0.86 : 0.62),
                C.bg
            ], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

struct SpinningDisc: View {
    let image: UIImage?
    let isPlaying: Bool
    @State private var angle: Double = 0
    @State private var lastTick = Date()
    private let timer = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.4))
                    .blur(radius: 26)
                    .frame(width: side * 0.86, height: side * 0.86)
                    .offset(y: 16)
                Group {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(colors: [C.accent.opacity(0.88), C.purple.opacity(0.85)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay(
                                Image(systemName: "music.note")
                                    .font(.system(size: side * 0.22, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.9))
                            )
                    }
                }
                .frame(width: side, height: side)
                .clipShape(Circle())

                Circle().strokeBorder(Color.white.opacity(0.13), lineWidth: 1)
                    .frame(width: side, height: side)
                Circle().strokeBorder(Color.white.opacity(0.055), lineWidth: 0.7)
                    .padding(side * 0.045)
                Circle().strokeBorder(Color.white.opacity(0.04), lineWidth: 0.7)
                    .padding(side * 0.08)
                Circle()
                    .fill(RadialGradient(colors: [Color.white.opacity(0.22), .clear],
                                         center: .topLeading, startRadius: 1, endRadius: side * 0.55))
                    .blendMode(.plusLighter)
                    .frame(width: side, height: side)
                    .clipShape(Circle())
            }
            .frame(width: side, height: side)
            .rotationEffect(.degrees(angle))
            .shadow(color: .black.opacity(0.45), radius: 30, x: 0, y: 18)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            .onReceive(timer) { now in
                let dt = min(0.1, max(0, now.timeIntervalSince(lastTick)))
                lastTick = now
                if isPlaying {
                    angle = (angle + dt * 18.0).truncatingRemainder(dividingBy: 360)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Lyrics row

struct LyricRowView: View {
    let line: LyricLine
    let isCurrent: Bool
    let isPast: Bool
    let sweep: Double
    let activeColor: Color

    var body: some View {
        Group {
            if isCurrent {
                KaraokeText(text: line.text, progress: sweep,
                            active: activeColor, base: C.sub.opacity(0.68),
                            font: .system(size: 21, weight: .semibold), lineLimit: 3)
                    .minimumScaleFactor(0.82)
            } else {
                Text(line.text)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(isPast ? activeColor.opacity(0.72) : C.sub)
                    .lineLimit(3)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.22), value: isCurrent)
    }
}
