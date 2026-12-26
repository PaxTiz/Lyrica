import Foundation

struct Cue {
    var id: Int
    var isBreak: Bool
    var line: TimedSegment
    /// Expanded view.
    var rows: [TimedSegment]

    var text: String { line.text }
    var show: TimeInterval { line.show }
}

/// Decides what to display, and when to send it. After 240 updates, macOS only accepts one update per second
/// and drops or delays the others, so each one also schedules what happens until the next.
struct Timeline {
    /// Period covered by one update: animations that start after `until` belong to the next one.
    struct Window {
        var from: TimeInterval
        var until: TimeInterval
    }

    /// Menu bar text, shown until the next chunk.
    struct Chunk {
        var id: Int
        var segment: TimedSegment
        var show: TimeInterval { segment.show }
    }

    struct Frame {
        var cue: Cue
        /// Sent in advance, because macOS only animates the fill of a segment that was first displayed empty.
        var upcoming: Cue?
        /// The visible chunk, then the ones that appear before the end of the next update.
        var chunks: [Chunk]
        var window: Window
    }

    /// Slightly more than the limit of macOS, to allow for irregular timers.
    static let minimumStep: TimeInterval = 1.05
    /// macOS limits animations to about 2 s, delay included. Twice the minimum, so that any longer gap can be split.
    static let maximumStep: TimeInterval = 2.1
    private static let anticipation: TimeInterval = 0.5
    private static let overlap: TimeInterval = 0.15
    private static let minimumBreak: TimeInterval = 4
    private static let breakDelay: TimeInterval = 0.8
    private static let maximumChunks = 5

    private(set) var cues: [Cue] = []
    private(set) var chunks: [Chunk] = []
    private(set) var updates: [TimeInterval] = []

    init() {}

    init(lines: [LyricLine], duration: TimeInterval, chunkLength: Int, rowLength: Int) {
        let segments = Self.segments(lines, duration: duration)
        cues = segments.enumerated().map { index, item in
            Cue(id: index, isBreak: item.isBreak, line: item.segment, rows: item.segment.split(maxLength: rowLength))
        }
        chunks = segments.flatMap { $0.segment.split(maxLength: chunkLength) }
            .enumerated().map { Chunk(id: $0, segment: $1) }
        updates = Self.updates(shows: cues.map(\.show), end: cues.last?.line.end ?? 0)
    }

    func frame(at position: TimeInterval) -> Frame? {
        guard let first = updates.first else { return nil }
        let from = updates.last { $0 <= position } ?? first
        let until = (updates.first { $0 > from } ?? from + Self.maximumStep) + Self.overlap
        guard let cue = cue(at: from) else { return nil }

        let visible = chunks.lastIndex { $0.show <= from } ?? 0
        let nextChunks = chunks[(visible + 1)...].prefix { $0.show < until + Self.maximumStep }
        return Frame(
            cue: cue,
            upcoming: cue.id + 1 < cues.count ? cues[cue.id + 1] : nil,
            chunks: [chunks[visible]] + nextChunks.prefix(Self.maximumChunks - 1),
            window: Window(from: from, until: until)
        )
    }

    func cue(at position: TimeInterval) -> Cue? {
        cues.last { $0.show <= position } ?? cues.first
    }

    func nextEvent(after position: TimeInterval) -> TimeInterval? {
        let nextCue = cues.first { $0.show > position }?.show
        return [updates.first { $0 > position }, nextCue].compactMap(\.self).min()
    }

    func nearestStart(to position: TimeInterval) -> TimeInterval? {
        cues.filter { !$0.isBreak }.map(\.line.start).min { abs($0 - position) < abs($1 - position) }
    }
}

// MARK: - Creation

private extension Timeline {
    static func segments(_ lines: [LyricLine], duration: TimeInterval) -> [(segment: TimedSegment, isBreak: Bool)] {
        var segments: [(segment: TimedSegment, isBreak: Bool)] = []
        var previousEnd: TimeInterval = 0
        for var segment in sungSegments(lines, duration: duration) {
            let isFirst = segments.isEmpty
            let followsBreak = segment.start - previousEnd >= minimumBreak
            segment.show = isFirst && !followsBreak ? 0 : max(previousEnd, segment.start - anticipation)
            if followsBreak {
                let start = isFirst ? 0 : previousEnd + breakDelay
                segments.append((TimedSegment(breakFrom: start, to: segment.show), true))
            }
            segments.append((segment, false))
            previousEnd = segment.end
        }
        if !segments.isEmpty, duration - previousEnd >= minimumBreak {
            segments.append((TimedSegment(breakFrom: previousEnd + breakDelay, to: duration), true))
        }
        return segments
    }

    static func sungSegments(_ lines: [LyricLine], duration: TimeInterval) -> [TimedSegment] {
        lines.enumerated().compactMap { index, line in
            guard !line.text.isEmpty else { return nil }
            let next = lines.dropFirst(index + 1).first { $0.time > line.time }?.time
            let limit = max(next ?? max(duration, line.time + 5), line.time + 0.3)
            return TimedSegment(line: line, limit: limit)
        }
    }

    /// One update per line if possible, plus others in between when lines are long.
    static func updates(shows: [TimeInterval], end: TimeInterval) -> [TimeInterval] {
        guard var last = shows.first else { return [] }
        var updates = [last]
        func fill(until time: TimeInterval) {
            let count = max(1, Int(((time - last) / maximumStep).rounded(.up)))
            updates += (1..<count).map { last + (time - last) * Double($0) / Double(count) }
        }
        for (index, show) in shows.enumerated().dropFirst() {
            let time = max(show, last + minimumStep)
            // Lines that are too short share the update of the next one.
            if index + 1 < shows.count, shows[index + 1] <= time { continue }
            fill(until: time)
            updates.append(time)
            last = time
        }
        fill(until: end)
        return updates
    }
}
