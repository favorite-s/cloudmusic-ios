import SwiftUI
import Combine
import UIKit

struct NowPlayingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var isUserScrolling = false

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
        // 对齐 iOS 系统返回手势：从屏幕左侧边缘向右滑 → 退出正在播放（封面页 / 歌词页都生效）。
        // NowPlayingView 是 ZStack 覆盖层（不是 NavigationStack），系统自带的 interactivePopGesture 不适用，
        // 这里补一个同样的左缘右滑；纵向滚动歌词 / 顶部下滑 / 上滑进歌词仍由各自手势处理。
        .simultaneousGesture(
            DragGesture(minimumDistance: 18, coordinateSpace: .global)
                .onEnded { value in
                    guard Self.isEdgeBackSwipe(value) else { return }
                    // 像系统返回一样逐级回退：歌词页 → 封面页；封面页 → 返回首页。
                    if model.isLyricsPage {
                        closeLyricsPage()
                    } else {
                        Haptic.tap()
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) {
                            model.dismissPlayer()
                        }
                    }
                }
        )
    }

    private static func isEdgeBackSwipe(_ value: DragGesture.Value) -> Bool {
        value.startLocation.x <= 36
            && value.translation.width > 64
            && abs(value.translation.width) > abs(value.translation.height) * 1.4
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
        // 对齐 Android：封面页整个上半区（封面 / 标题 / 歌手 / 两行歌词 / 空白）轻点或上滑 → 歌词页。
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { openLyricsPage() }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if Self.isUpwardSwitch(value.translation) { openLyricsPage() }
                }
        )
    }

    private func openLyricsPage() {
        guard !model.isLyricsPage else { return }
        Haptic.tap()
        withAnimation(.easeInOut(duration: 0.26)) { model.isLyricsPage = true }
    }

    private func closeLyricsPage() {
        guard model.isLyricsPage else { return }
        Haptic.tap()
        withAnimation(.easeInOut(duration: 0.26)) { model.isLyricsPage = false }
    }

    private static func isUpwardSwitch(_ t: CGSize) -> Bool {
        t.height < -36 && abs(t.height) > abs(t.width) * 1.2
    }

    private static func isDownwardSwitch(startY: CGFloat, _ t: CGSize) -> Bool {
        startY < 290 && t.height > 36 && abs(t.height) > abs(t.width) * 1.2
    }

    @ViewBuilder private var collapsedLyrics: some View {
        if !model.lyrics.isEmpty {
            let time = model.progress + offsetSeconds
            let pair = LyricsLogic.currentAndNext(lines: model.lyrics, at: time)
            VStack(spacing: 7) {
                if let cur = pair.current {
                    let idx = model.currentLine
                    SmoothKaraokeText(text: cur.text, lineIndex: idx,
                                      lines: model.lyrics, time: time, duration: model.duration,
                                      isPlaying: model.isPlaying,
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
        // 对齐 Android：在歌词页顶部空白区域下滑回封面（从歌词行中间下滑仍只滚歌词，不会退出）。
        .simultaneousGesture(
            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onChanged { _ in
                    if !isUserScrolling { isUserScrolling = true }
                }
                .onEnded { value in
                    isUserScrolling = false
                    if Self.isDownwardSwitch(startY: value.startLocation.y, value.translation) {
                        closeLyricsPage()
                    }
                }
        )
    }

    private var lyricsScroll: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    let time = model.progress + offsetSeconds
                    VStack(spacing: 13) {
                        Color.clear.frame(height: max(30, geo.size.height * 0.32))
                        ForEach(model.lyrics) { line in
                            LyricRowView(line: line, lines: model.lyrics, time: time,
                                         duration: model.duration,
                                         isPlaying: model.isPlaying && !isUserScrolling,
                                         isCurrent: line.id == model.currentLine,
                                         isPast: model.currentLine >= 0 && line.id < model.currentLine,
                                         activeColor: lyricColor,
                                         onTap: {
                                             Haptic.tap()
                                             model.seek(to: max(0, line.time - offsetSeconds), resumeIfPaused: false)
                                         })
                                .id(line.id)
                        }
                        Color.clear.frame(height: max(30, geo.size.height * 0.42))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
                    // 对齐 Android：点到歌词行以外的空白（两侧留白 / 上下空白）回封面页。
                    // 注意：行内 Tap 只覆盖文字本身（LyricRowView 内），不能覆盖整行宽度，
                    // 否则左右留白也会被当成“点歌词行”，永远关不掉歌词页（用户真机反馈）。
                    .background(
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { closeLyricsPage() }
                    )
                }
                // 对齐 Android：点歌词空白处（不是歌词行）回到封面页。
                .onTapGesture { closeLyricsPage() }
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
                    if !isUserScrolling { scrollToCurrent(proxy, animated: true) }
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
        // 对齐 Android：只有「歌词 -0.5s」「歌词 +0.5s」两个胶囊（不再放中间的偏移数值）。
        HStack(spacing: 8) {
            offsetPill("歌词 -0.5s") { model.adjustLyricOffset(deltaMs: -500) }
            offsetPill("歌词 +0.5s") { model.adjustLyricOffset(deltaMs: 500) }
        }
        .frame(maxWidth: .infinity)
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
        .accessibilityLabel(title)
        .accessibilityHint("长按把歌词偏移归零")
        // 外观与 Android 一样没有中间数值；长按任一胶囊可把偏移归零（隐藏复位）。
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in
                    guard model.lyricOffsetMs != 0 else { return }
                    Haptic.tap()
                    model.resetLyricOffset()
                    model.showToast("歌词偏移已归零")
                }
        )
    }

    private func toolsRow(song: Song) -> some View {
        // 对齐 Android：两个等宽纯文字按钮（换歌词 / 下载），不带图标和圆点分隔。
        HStack(spacing: 0) {
            Button {
                Haptic.tap()
                model.openLyricSearch()
            } label: {
                Text("换歌词")
                    .font(.system(size: 12))
                    .foregroundStyle(C.sub)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.95))

            Button {
                Haptic.tap()
                model.handleDownloadButton(song)
            } label: {
                Text(downloadTitle(song))
                    .font(.system(size: 12))
                    .foregroundStyle(C.sub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.95))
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
        // 对齐 Android：模式 36 / 上下一首 48（玻璃圆底）/ 播放 72（主题色圆）/ 红心 36（玻璃圆底）。
        HStack(spacing: 0) {
            Button {
                Haptic.tap()
                model.cyclePlayMode()
            } label: {
                Image(systemName: modeIcon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(C.sub)
                    .frame(width: 36, height: 36)
                    .background(C.surface2.opacity(0.92), in: Circle())
                    .overlay(Circle().stroke(C.border.opacity(0.7), lineWidth: 0.8))
                    .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.94))
            .accessibilityLabel("播放模式：\(model.playModeName)")
            .padding(.trailing, 6)

            glassControl("backward.fill", size: 48, icon: 19) { model.previous() }
                .padding(.horizontal, 18)

            Button {
                Haptic.tap()
                model.togglePlay()
            } label: {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [C.accent, C.accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 72, height: 72)
                        .shadow(color: C.accent.opacity(0.42), radius: 14, y: 6)
                    if model.isPreparing {
                        ProgressView().tint(.white).scaleEffect(1.0)
                    } else {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 29, weight: .bold))
                            .foregroundStyle(.white)
                            // 去掉 Android 式 2.5pt 右移：SF Symbols play.fill 自身已光学对齐，
                            // 再 += 偏移会在 72pt 蓝色圆里明显偏右；pause.fill 不加偏移时居中。
                    }
                }
                .frame(width: 72, height: 72)
                .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.92))
            .disabled(model.isPreparing)
            .padding(.horizontal, 8)

            glassControl("forward.fill", size: 48, icon: 19) { model.next() }
                .padding(.horizontal, 18)

            HeartButton(song: song, iconSize: 19, showBackground: true, backgroundDiameter: 36)
                .padding(.leading, 8)
        }
        .frame(maxWidth: .infinity)
    }

    private func glassControl(_ systemName: String, size: CGFloat, icon: CGFloat,
                              action: @escaping () -> Void) -> some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: icon, weight: .semibold))
                .foregroundStyle(C.text)
                .frame(width: size, height: size)
                .background(C.surface2.opacity(0.92), in: Circle())
                .overlay(Circle().stroke(C.border.opacity(0.7), lineWidth: 0.8))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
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
    @State private var baseAngle: Double = 0
    @State private var anchorDate: Date = Date()

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                // 阴影 / 高光 / 圆环都静止不动，只在封面图层上做旋转。
                // 旧实现把带 shadow + blur 的整个合成层每帧旋转，会强制离屏重算，真机转得很卡。
                Circle()
                    .fill(Color.black.opacity(0.4))
                    .blur(radius: 26)
                    .frame(width: side * 0.86, height: side * 0.86)
                    .offset(y: 16)

                // TimelineView 按显示刷新率给角度；只重绘封面这一层（GPU 合成）。
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying)) { context in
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
                    .rotationEffect(.degrees(angle(at: context.date)))
                    .frame(width: side, height: side)
                }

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
                    .allowsHitTesting(false)
            }
            .frame(width: side, height: side)
            // 不再给整个可旋转合成层挂 .shadow：阴影会造成每帧离屏重算。
            // 立体感由上面那张静止的模糊黑圆提供（它在 TimelineView 之外，只画一次）。
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: isPlaying) { playing in
            let now = Date()
            if playing {
                anchorDate = now
            } else {
                baseAngle = (baseAngle + max(0, now.timeIntervalSince(anchorDate)) * 18.0)
                    .truncatingRemainder(dividingBy: 360)
                anchorDate = now
            }
        }
    }

    /// 18°/s；暂停后停在当前角度，继续播放从该角度接着转。
    private func angle(at date: Date) -> Double {
        if isPlaying {
            let elapsed = max(0, date.timeIntervalSince(anchorDate))
            return (baseAngle + elapsed * 18.0).truncatingRemainder(dividingBy: 360)
        }
        return baseAngle
    }
}

// MARK: - Lyrics row

struct LyricRowView: View {
    let line: LyricLine
    let lines: [LyricLine]
    let time: Double
    let duration: Double
    let isPlaying: Bool
    let isCurrent: Bool
    let isPast: Bool
    let activeColor: Color
    let onTap: () -> Void

    var body: some View {
        Group {
            if isCurrent {
                SmoothKaraokeText(text: line.text, lineIndex: line.id, lines: lines,
                                  time: time, duration: duration, isPlaying: isPlaying,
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
        // 只有文字本身是「点歌词跳转」的命中区；整行空白（含左右留白）要让给背景的“点空白回封面”。
        .contentShape(Rectangle())
        .highPriorityGesture(TapGesture().onEnded { onTap() })
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.vertical, 3)
        .animation(.easeInOut(duration: 0.22), value: isCurrent)
    }
}
