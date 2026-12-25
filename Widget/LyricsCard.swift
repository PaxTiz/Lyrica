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

    private var currentLine: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(state.current) { segment in
                KaraokeText(
                    segment: segment,
                    window: state.currentWindow,
                    state: state,
                    font: .system(size: LyricsFontSize.expanded, weight: .bold),
                    color: .white,
                    minimumScale: 0.7
                )
            }
        }
        .padding(.vertical, 2)
        .id(state.currentID)
        .transition(.push(from: .bottom))
    }

    private func neighbor(_ row: LyricsAttributes.Row, opacity: Double) -> some View {
        Text(row.text)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white.opacity(opacity))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .id(row.id)
            .transition(.push(from: .bottom))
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
