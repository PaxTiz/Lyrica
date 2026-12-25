import Foundation

struct Cue {
    var id: Int
    var isBreak: Bool
    var line: TimedSegment
    /// Expanded view.
    var rows: [TimedSegment]
    /// Menu bar, shown one after the other.
    var chunks: [TimedSegment]
    var events: [TimeInterval]

    var text: String { line.text }
    var show: TimeInterval { line.show }
}

struct Timeline {
    /// Period covered by one update: animations that start after `until` belong to the next one.
    struct Window {
        var from: TimeInterval
        var until: TimeInterval
    }

    struct Frame {
        var cue: Cue
        var chunk: TimedSegment
        var rowsWindow: Window
        var chunkWindow: Window
    }

    private static let anticipation: TimeInterval = 0.5
    /// macOS only animates the fill of a segment that was first displayed empty.
    private static let appearance: TimeInterval = 0.3
    /// macOS limits animations to about 2 s, delay included.
    private static let maximumStep: TimeInterval = 1
    private static let overlap: TimeInterval = 0.15
    private static let minimumBreak: TimeInterval = 4
    private static let breakDelay: TimeInterval = 0.8

    private(set) var cues: [Cue] = []

    init() {}

    init(lines: [LyricLine], duration: TimeInterval, chunkLength: Int, rowLength: Int) {
        let segments = Self.segments(lines, duration: duration)
        cues = segments.enumerated().map { index, item in
            let segment = item.segment
            let next = index + 1 < segments.count ? segments[index + 1].segment.show : max(duration, segment.end)
            let chunks = segment.split(maxLength: chunkLength)
            return Cue(
                id: index,
                isBreak: item.isBreak,
                line: segment,
                rows: segment.split(maxLength: rowLength),
                chunks: chunks,
                events: Self.events(shows: chunks.map(\.show), end: segment.end, next: next)
            )
        }
    }

    func frame(at position: TimeInterval) -> Frame? {
        guard let index = index(at: position) else { return nil }
        let cue = cues[index]
        let chunk = cue.chunks.last { $0.show <= position } ?? cue.chunks[0]
        let from = cue.events.last { $0 <= position } ?? cue.show
        let until = (cue.events.first { $0 > position } ?? from + Self.maximumStep) + Self.overlap
        func window(_ show: TimeInterval) -> Window {
            let isAppearing = from - show < Self.appearance - 0.001
            return Window(from: from, until: isAppearing ? show : until)
        }
        return Frame(cue: cue, chunk: chunk, rowsWindow: window(cue.show), chunkWindow: window(chunk.show))
    }

    func nextEvent(after position: TimeInterval) -> TimeInterval? {
        guard let index = index(at: position) else { return nil }
        let nextCue = index + 1 < cues.count ? cues[index + 1].show : nil
        return [cues[index].events.first { $0 > position }, nextCue].compactMap(\.self).min()
    }

    func nearestStart(to position: TimeInterval) -> TimeInterval? {
        cues.filter { !$0.isBreak }.map(\.line.start).min { abs($0 - position) < abs($1 - position) }
    }

    private func index(at position: TimeInterval) -> Int? {
        guard !cues.isEmpty else { return nil }
        return max(0, (cues.firstIndex { $0.show > position } ?? cues.count) - 1)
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

    static func events(shows: [TimeInterval], end: TimeInterval, next: TimeInterval) -> [TimeInterval] {
        let fixed = Set(shows + shows.map { $0 + appearance }).filter { $0 < next }.sorted()
        let last = max(fixed.last ?? 0, min(end, next))
        return zip(fixed, fixed.dropFirst() + [last]).flatMap { start, stop in
            let count = max(1, Int(((stop - start) / maximumStep).rounded(.up)))
            return (0..<count).map { start + (stop - start) * Double($0) / Double(count) }
        }
    }
}
