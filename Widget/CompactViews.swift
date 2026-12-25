import SwiftUI

/// macOS limits each region to about 110 pt. A fixed width keeps the neighboring icons still.
private let regionWidth: CGFloat = 108

struct CompactLeading: View {
    let state: LyricsState

    var body: some View {
        if state.compact.count == 2 {
            CompactLine(segment: state.compact[0], state: state)
                .frame(width: regionWidth, alignment: .trailing)
        } else {
            ArtworkView(data: state.artwork, size: 18)
        }
    }
}

struct CompactTrailing: View {
    let state: LyricsState

    var body: some View {
        if let segment = state.compact.last {
            CompactLine(segment: segment, state: state)
                .frame(width: regionWidth, alignment: .leading)
        }
    }
}

private struct CompactLine: View {
    let segment: LyricsAttributes.Segment
    let state: LyricsState

    var body: some View {
        KaraokeText(
            segment: segment,
            window: state.compactWindow,
            state: state,
            font: .system(size: LyricsFontSize.compact, weight: .semibold),
            color: state.accentColor,
            minimumScale: 0.75
        )
        .opacity(state.isPlaying ? 1 : 0.6)
        .id(segment.id)
        .transition(.push(from: .bottom))
    }
}
