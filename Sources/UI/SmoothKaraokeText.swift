import SwiftUI

/// 帧级平滑的 KTV 扫光。
///
/// 模型里的 `progress` 每 0.1s 才更新一次（AVPlayer periodic observer），如果扫光直接用它，
/// 填充边界就会 10Hz 一跳。这里按最近一次 progress + 经过时间外推到当前帧，
/// 再用 `TimelineView(.animation)` 每一帧重算扫光比例——填充边界连续移动，不再一卡一卡。
/// 暂停时不再外推（画面停住）；拖进度 / 切歌 / 改偏移时由 `time` 变化立即重新锚定。
struct SmoothKaraokeText: View {
    let text: String
    let lineIndex: Int
    let lines: [LyricLine]
    let time: Double
    let duration: Double
    let isPlaying: Bool
    let active: Color
    let base: Color
    let font: Font
    var lineLimit: Int = 2

    @State private var anchorTime: Double
    @State private var anchorDate: Date

    init(text: String, lineIndex: Int, lines: [LyricLine], time: Double, duration: Double,
         isPlaying: Bool, active: Color, base: Color, font: Font, lineLimit: Int = 2) {
        self.text = text
        self.lineIndex = lineIndex
        self.lines = lines
        self.time = time
        self.duration = duration
        self.isPlaying = isPlaying
        self.active = active
        self.base = base
        self.font = font
        self.lineLimit = lineLimit
        _anchorTime = State(initialValue: time)
        _anchorDate = State(initialValue: Date())
    }

    var body: some View {
        // 上限 60Hz（默认 .animation 在 ProMotion 上可能跑 120Hz，扫光/滚动时会白耗 GPU）。
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying)) { context in
            KaraokeText(text: text,
                        progress: sweep(at: context.date),
                        active: active,
                        base: base,
                        font: font,
                        lineLimit: lineLimit)
        }
        .onChange(of: time) { newValue in reanchor(newValue) }
        .onChange(of: lineIndex) { _ in reanchor(time) }
        .onChange(of: text) { _ in reanchor(time) }
        .onChange(of: isPlaying) { _ in reanchor(time) }
    }

    private func reanchor(_ value: Double) {
        anchorTime = value
        anchorDate = Date()
    }

    private func sweep(at date: Date) -> Double {
    // 外推最多 1.15s：列表页 progress 1.0s 发布一次时底栏扫光仍连续；
    // 即使没有拿到新 tick（缓冲/卡顿）也不会跑飞；下一次 tick 会重新锚定。
    let elapsed = max(0, min(1.15, date.timeIntervalSince(anchorDate)))
        let current = anchorTime + (isPlaying ? elapsed : 0)
        return LyricsLogic.sweepProgress(at: current, index: lineIndex, lines: lines, duration: duration)
    }
}

/// 底栏单行歌词：**每一帧**都按 `anchor + 已过时间` 自己求当前行 + 扫光比例。
///
/// 2.3.5：之前底栏的“当前行是哪句”由父视图按 progress 发布频率（列表页 1.0s）计算，
/// 换行会晚最多 1 秒，扫光也被整页重算节流拖慢；Android 底栏是 150ms tick + 连续外推。
/// 这里把换行判断移进 TimelineView：父视图仍只 1.0s 发布一次，但底栏这一小块每帧自己算，
/// 换行与扫光都对齐音频时间，不牵动整个列表。
struct SmoothKaraokeLine: View {
    let lines: [LyricLine]
    let time: Double
    let duration: Double
    let isPlaying: Bool
    let active: Color
    let base: Color
    let font: Font
    var lineLimit: Int = 1

    @State private var anchorTime: Double
    @State private var anchorDate: Date

    init(lines: [LyricLine], time: Double, duration: Double, isPlaying: Bool,
         active: Color, base: Color, font: Font, lineLimit: Int = 1) {
        self.lines = lines
        self.time = time
        self.duration = duration
        self.isPlaying = isPlaying
        self.active = active
        self.base = base
        self.font = font
        self.lineLimit = lineLimit
        _anchorTime = State(initialValue: time)
        _anchorDate = State(initialValue: Date())
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying)) { context in
            let at = currentTime(context.date)
            let idx = LyricsLogic.index(at: at, lines: lines)
            if idx >= 0, idx < lines.count {
                KaraokeText(text: lines[idx].text,
                            progress: LyricsLogic.sweepProgress(at: at, index: idx, lines: lines, duration: duration),
                            active: active, base: base, font: font, lineLimit: lineLimit)
            } else if let first = lines.first {
                // 还没唱到第一句：显示第一句暗色（与 Android upcoming 行一致）。
                Text(first.text)
                    .font(font)
                    .foregroundStyle(base)
                    .lineLimit(lineLimit)
                    .multilineTextAlignment(.center)
            }
        }
        .onChange(of: time) { newValue in reanchor(newValue) }
        .onChange(of: lines) { _ in reanchor(time) }
        .onChange(of: isPlaying) { _ in reanchor(time) }
    }

    private func currentTime(_ date: Date) -> Double {
        let elapsed = max(0, min(1.15, date.timeIntervalSince(anchorDate)))
        return anchorTime + (isPlaying ? elapsed : 0)
    }

    private func reanchor(_ value: Double) {
        anchorTime = value
        anchorDate = Date()
    }
}
