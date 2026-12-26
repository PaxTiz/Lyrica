import AppKit

extension TimeInterval {
    var milliseconds: Int { Int((self * 1000).rounded()) }
}

struct LyricsStateBuilder {
    private static let previousCount = 2
    private static let nextCount = 7

    let track: Track
    let artwork: Artwork?
    let isFavorite: Bool?
    let width: CompactWidth
    let start: Date
    let pausedAt: Date?

    func state(message: String) -> LyricsState {
        let segment = LyricsAttributes.Segment(id: 0, text: message, strips: [])
        return LyricsState(
            title: track.title,
            artist: track.artist,
            artwork: artwork?.thumbnail,
            accent: artwork?.accent,
            isFavorite: isFavorite,
            current: .init(id: -1, rows: [segment]),
            compact: [.init(id: -1, show: 0, segments: [segment])],
            start: start,
            end: start + max(track.duration, 1),
            pausedAt: pausedAt
        )
    }

    func state(for frame: Timeline.Frame, in timeline: Timeline, at position: TimeInterval) -> LyricsState {
        let cue = frame.cue
        let from = max(position, frame.window.from)
        let frozen = pausedAt == nil ? nil : Timeline.Window(from: from, until: from + 0.001)

        var state = state(message: cue.text)
        state.isSynced = true
        state.previous = rows(timeline.cues[..<cue.id].filter { !$0.isBreak }.suffix(Self.previousCount))
        state.current = block(cue)
        state.upcoming = frame.upcoming.map(block)
        state.next = rows(timeline.cues[(cue.id + 1)...].lazy.filter { !$0.isBreak }.prefix(Self.nextCount))
        state.compact = frame.chunks.map(chunk)
        state.window = .init(frozen ?? frame.window)
        return state
    }

    private func block(_ cue: Cue) -> LyricsAttributes.Block {
        let font = NSFont.systemFont(ofSize: LyricsFontSize.expanded, weight: .bold)
        return .init(id: cue.id, rows: cue.rows.map { .init($0, font: font) })
    }

    private func chunk(_ chunk: Timeline.Chunk) -> LyricsAttributes.Chunk {
        let font = NSFont.systemFont(ofSize: LyricsFontSize.compact, weight: .semibold)
        let segments = width == .wide ? chunk.segment.halves : [chunk.segment]
        return .init(id: chunk.id, show: chunk.show.milliseconds, segments: segments.map { .init($0, font: font) })
    }

    private func rows(_ cues: some Sequence<Cue>) -> [LyricsAttributes.Row] {
        cues.map { .init(id: $0.id, text: $0.text) }
    }
}

extension LyricsAttributes.Window {
    init(_ window: Timeline.Window) {
        self.init(from: window.from.milliseconds, until: window.until.milliseconds)
    }
}

extension LyricsAttributes.Segment {
    init(_ segment: TimedSegment, font: NSFont) {
        let text = segment.text
        func width(_ count: Int) -> Double {
            NSAttributedString(string: String(text.prefix(count)), attributes: [.font: font]).size().width
        }
        let total = max(width(text.count), 1)
        var position = 0.0
        var strips: [LyricsAttributes.Strip] = []
        for part in segment.parts {
            let target = width(part.upTo) / total * 1000
            // Long notes are cut because macOS limits the duration of animations.
            let count = max(1, Int((part.end - part.start).rounded(.up)))
            let duration = (part.end - part.start) / Double(count)
            for index in 0..<count {
                let end = position + (target - position) * Double(index + 1) / Double(count)
                let start = part.start - segment.start + duration * Double(index)
                strips.append(.init(end: Int(end.rounded()), start: start.milliseconds, duration: duration.milliseconds))
            }
            position = target
        }
        self.init(id: segment.start.milliseconds, text: text, strips: strips)
    }
}
