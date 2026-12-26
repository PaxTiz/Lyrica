import SwiftUI

struct LyricsCard: View {
    let state: LyricsState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            LyricsLines(state: state)
            SongProgress(state: state)
        }
        .foregroundStyle(.white)
        .frame(width: 372)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ArtworkView(data: state.artwork, size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(state.title).font(.system(size: 13, weight: .semibold))
                Text(state.artist).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            FavoriteButton(state: state)
            Image(systemName: state.isPlaying ? "waveform" : "pause.fill")
                .foregroundStyle(state.accentColor)
                .accessibilityLabel(state.isPlaying ? "Playing" : "Paused")
        }
    }
}

private struct LyricsLines: View {
    let state: LyricsState

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(state.previous.enumerated()), id: \.element.id) { position, row in
                neighbor(row, opacity: position == state.previous.count - 1 ? 0.35 : 0.2)
            }
            currentLine
            ForEach(Array(state.next.enumerated()), id: \.element.id) { position, row in
                neighbor(row, opacity: max(0.6 - Double(position) * 0.04, 0.35))
            }
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: state.isSynced ? 16 : 0)
            }
        }
    }

    /// Fixed, so that the card does not change size with every line.
    private var height: CGFloat? { state.isSynced ? 292 : nil }

    /// The upcoming line waits in the same place, invisible and without height.
    private var currentLine: some View {
        ZStack(alignment: .topLeading) {
            ForEach([state.current, state.upcoming].compactMap(\.self)) { block in
                let isCurrent = block.id == state.current.id
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(block.rows) { segment in
                        KaraokeText(
                            segment: segment,
                            state: state,
                            font: .system(size: LyricsFontSize.expanded, weight: .bold),
                            color: .white,
                            minimumScale: 0.7
                        )
                    }
                }
                .padding(.vertical, 2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: isCurrent ? nil : 0, alignment: .top)
                .opacity(isCurrent ? 1 : 0)
                .offset(y: isCurrent ? 0 : 20)
                .accessibilityHidden(!isCurrent)
                // The previous line reappears above, so fading it out here would only overlap the new one.
                .transition(.identity)
            }
        }
    }

    private func neighbor(_ row: LyricsAttributes.Row, opacity: Double) -> some View {
        Text(row.text)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white.opacity(opacity))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .id(row.id)
            // A line that leaves the list is already displayed in the center, so fading it out would overlap.
            .transition(.asymmetric(insertion: .opacity, removal: .identity))
    }
}

private struct SongProgress: View {
    let state: LyricsState

    var body: some View {
        bar
            .progressViewStyle(.linear)
            .tint(.white.opacity(0.7))
            .scaleEffect(y: 0.6)
    }

    @ViewBuilder
    private var bar: some View {
        if let pausedAt = state.pausedAt {
            let fraction = pausedAt.timeIntervalSince(state.start) / state.end.timeIntervalSince(state.start)
            ProgressView(value: min(max(fraction, 0), 1))
        } else {
            ProgressView(timerInterval: state.start...max(state.end, state.start + 0.1), countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
        }
    }
}
