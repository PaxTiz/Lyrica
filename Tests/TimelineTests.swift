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
        let chunks = timeline([LyricLine(time: 0, text: "Then another one that keeps the beat", end: 3)]).chunks.map(\.segment)
        #expect(chunks.prefix(2).map(\.text) == ["Then another one", "that keeps the beat"])
        #expect(chunks[1].show <= chunks[1].start)
        #expect(chunks[1].halves.map(\.text) == ["that keeps", "the beat"])
    }

    /// Rap: several chunks per line, and lines of about a second.
    private var fastSong: Timeline {
        let gaps = [1.3, 0.6, 2.4, 1.0, 0.4, 0.4, 1.9, 3.1, 2.15, 9, 1.2]
        var time = 0.5
        let lines = (0..<60).map { index in
            defer { time += gaps[index % gaps.count] }
            return LyricLine(time: time, text: "Line \(index) with quite a lot of words to sing quickly")
        }
        return timeline(lines, duration: time + 10)
    }

    @Test func neverSendsMoreThanOneUpdatePerSecond() {
        let updates = fastSong.updates
        let steps = zip(updates, updates.dropFirst()).map { $1 - $0 }
        #expect(steps.allSatisfy { $0 > 1.04 && $0 < Timeline.maximumStep + 0.001 })
    }

    @Test func showsFastLinesWithoutFallingBehind() throws {
        let timeline = fastSong
        for update in timeline.updates {
            let frame = try #require(timeline.frame(at: update))
            #expect(frame.cue.id == timeline.cue(at: update)?.id)
        }
        for cue in timeline.cues {
            let shown = try #require(timeline.updates.first { $0 >= cue.show - 0.001 })
            #expect(shown - cue.show <= Timeline.minimumStep)
        }
    }

    @Test func sendsChunksBeforeTheyAppear() throws {
        let timeline = fastSong
        for (previous, update) in zip(timeline.updates, timeline.updates.dropFirst()) {
            let sent = try #require(timeline.frame(at: previous)).chunks.map(\.id)
            let frame = try #require(timeline.frame(at: update))
            let appearing = frame.chunks.filter { $0.show >= update && $0.show < frame.window.until }
            #expect(sent.count == 5 || appearing.allSatisfy { sent.contains($0.id) })
        }
    }

    @Test func coversEveryMoment() throws {
        let timeline = timeline([LyricLine(time: 0, text: "A line that is long enough to last", end: 8)])
        for (update, next) in zip(timeline.updates, timeline.updates.dropFirst()) {
            let window = try #require(timeline.frame(at: update)).window
            #expect(window.from == update && window.until > next)
        }
        #expect(timeline.updates.count > 3)
    }

    @Test func findsNearestStart() {
        let timeline = timeline([LyricLine(time: 1, text: "One", end: 2), LyricLine(time: 4, text: "Two", end: 5)])
        #expect(timeline.nearestStart(to: 3.2) == 4)
    }
}
