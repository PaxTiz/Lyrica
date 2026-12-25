import Foundation
import Testing

struct TimelineTests {
    private func timeline(_ lines: [LyricLine], duration: TimeInterval = 60) -> Timeline {
        Timeline(lines: lines, duration: duration, chunkLength: 20, rowLength: 30)
    }

    @Test func showsLinesSlightlyEarly() {
        let cues = timeline([
            LyricLine(time: 1, text: "One", end: 2),
            LyricLine(time: 4, text: "Two", end: 5),
            LyricLine(time: 5.1, text: "Three", end: 6),
        ], duration: 7).cues
        #expect(cues.map(\.show) == [0, 3.5, cues[1].line.end])
        #expect(cues.allSatisfy { $0.show <= $0.line.start })
    }

    @Test func addsBreaksOnlyInLongGaps() {
        let long = timeline([LyricLine(time: 10, text: "One", end: 11), LyricLine(time: 30, text: "Two", end: 31)], duration: 32)
        #expect(long.cues.map(\.isBreak) == [true, false, true, false])
        let short = timeline([LyricLine(time: 1, text: "One", end: 2), LyricLine(time: 4, text: "Two", end: 5)], duration: 6)
        #expect(short.cues.map(\.isBreak) == [false, false])
    }

    @Test func balancesChunksWithoutCuttingWords() {
        let cue = timeline([LyricLine(time: 0, text: "Then another one that keeps the beat", end: 3)]).cues[0]
        #expect(cue.chunks.map(\.text) == ["Then another one", "that keeps the beat"])
        #expect(cue.chunks[1].show <= cue.chunks[1].start)
        #expect(cue.chunks[1].halves.map(\.text) == ["that keeps", "the beat"])
    }

    @Test func startsEmptyThenFills() throws {
        let timeline = timeline([LyricLine(time: 0, text: "One two three", end: 3)])
        let appearing = try #require(timeline.frame(at: 0))
        #expect(appearing.rowsWindow.until == 0)
        let singing = try #require(timeline.frame(at: 0.3))
        #expect(singing.rowsWindow.from == 0.3 && singing.rowsWindow.until > 0.3)
    }

    @Test func coversEveryWordWithoutLongAnimations() throws {
        let timeline = timeline([LyricLine(time: 0, text: "A line that is long enough to last", end: 8)])
        var position = 0.0
        while let next = timeline.nextEvent(after: position), next < timeline.cues[0].line.end {
            #expect(next - position <= 1.001)
            let frame = try #require(timeline.frame(at: position))
            #expect(frame.rowsWindow.until >= next || position == 0)
            position = next
        }
        #expect(position > 0)
    }

    @Test func findsNearestStart() {
        let timeline = timeline([LyricLine(time: 1, text: "One", end: 2), LyricLine(time: 4, text: "Two", end: 5)])
        #expect(timeline.nearestStart(to: 3.2) == 4)
    }
}
