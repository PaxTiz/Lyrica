import SwiftUI

/// macOS limits each region to about 110 pt. A fixed width keeps the neighboring icons still.
private let regionWidth: CGFloat = 108

struct CompactLeading: View {
    let state: LyricsState

    var body: some View {
        if state.isWide {
            CompactLines(state: state, region: 0, alignment: .trailing)
        } else {
            ArtworkView(data: state.artwork, size: 18)
        }
    }
}

struct CompactTrailing: View {
    let state: LyricsState

    var body: some View {
        CompactLines(state: state, region: state.isWide ? 1 : 0, alignment: .leading)
    }
}

private extension LyricsState {
    var isWide: Bool { compact.contains { $0.segments.count == 2 } }
}

/// Chunks are stacked, and each one appears and disappears on its own: they can change faster than the
/// one update per second that macOS allows.
private struct CompactLines: View {
    let state: LyricsState
    let region: Int
    let alignment: Alignment

    var body: some View {
        ZStack(alignment: alignment) {
            ForEach(Array(state.compact.enumerated()), id: \.element.id) { index, chunk in
                let next = index + 1 < state.compact.count ? state.compact[index + 1].show : nil
                if let segment = segment(of: chunk) {
                    CompactLine(segment: segment, show: chunk.show, hide: next, state: state)
                }
            }
        }
        .frame(width: regionWidth, alignment: alignment)
        .opacity(state.isPlaying ? 1 : 0.6)
    }

    /// In wide mode, a single word stays in the trailing region.
    private func segment(of chunk: LyricsAttributes.Chunk) -> LyricsAttributes.Segment? {
        guard state.isWide, chunk.segments.count == 1 else {
            return region < chunk.segments.count ? chunk.segments[region] : nil
        }
        return region == 1 ? chunk.segments[0] : nil
    }
}

private struct CompactLine: View {
    let segment: LyricsAttributes.Segment
    let show: Int
    let hide: Int?
    let state: LyricsState

    var body: some View {
        let isShown = show < state.window.until
        let isHidden = hide.map { $0 < state.window.until } ?? false
        KaraokeText(
            segment: segment,
            state: state,
            font: .system(size: LyricsFontSize.compact, weight: .semibold),
            color: state.accentColor,
            minimumScale: 0.75
        )
        .opacity(isShown ? 1 : 0)
        .offset(y: isShown ? 0 : 8)
        .animation(animation(at: show), value: isShown)
        .opacity(isHidden ? 0 : 1)
        .offset(y: isHidden ? -8 : 0)
        .animation(animation(at: hide ?? 0), value: isHidden)
        .transition(.identity)
    }

    private func animation(at time: Int) -> Animation {
        .easeOut(duration: 0.2).delay(Double(max(time - state.window.from, 0)) / 1000)
    }
}
