import SwiftUI

/// Each word has its own strip and animation delay, so one update can schedule several words.
/// A timed `ProgressView` would be simpler, but macOS 27.3 does not render it as a mask.
struct KaraokeText: View {
    let segment: LyricsAttributes.Segment
    let state: LyricsState
    let font: Font
    let color: Color
    let minimumScale: CGFloat

    var body: some View {
        if state.isSynced {
            label
                .foregroundStyle(.white.opacity(0.42))
                .overlay {
                    label
                        .foregroundStyle(color)
                        .mask(alignment: .leading) { fill }
                }
        } else {
            label.foregroundStyle(.white)
        }
    }

    private var label: some View {
        Text(segment.text)
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(minimumScale)
    }

    private var fill: some View {
        GeometryReader { geometry in
            ForEach(segment.strips.indices, id: \.self) { index in
                let strip = segment.strips[index]
                let unit = geometry.size.width / 1000
                let start = index == 0 ? 0 : CGFloat(segment.strips[index - 1].end) * unit
                let end = CGFloat(strip.end) * unit
                let isSung = segment.id + strip.start < state.window.until
                Rectangle()
                    // At exactly zero, macOS would not create the mask and could not animate it.
                    .scaleEffect(x: isSung ? 1 : 0.0005, anchor: .leading)
                    .animation(animation(for: strip), value: isSung)
                    // Overlaps the next strip slightly to hide the seam.
                    .frame(width: max(end - start, 0) + 0.5)
                    .offset(x: start)
            }
        }
    }

    /// A word that has already started catches up to end on time.
    private func animation(for strip: LyricsAttributes.Strip) -> Animation {
        guard state.isPlaying else { return .linear(duration: 0.1) }
        let stripStart = segment.id + strip.start
        let start = max(stripStart, state.window.from)
        let end = max(stripStart + strip.duration, start + 60)
        return .linear(duration: Double(end - start) / 1000).delay(Double(start - state.window.from) / 1000)
    }
}
