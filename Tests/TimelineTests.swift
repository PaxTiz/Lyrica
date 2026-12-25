import Foundation
import Testing

struct TimelineTests {
    private func timeline(_ lines: [LyricLine], duration: TimeInterval = 60, chunk: Int = 20) -> Timeline {
        Timeline(lines: lines, duration: duration, chunkLength: chunk, rowLength: 30)
    }

    @Test func showsLinesSlightlyEarly() {
        let cues = timeline([
            LyricLine(time: 1, text: "Un", end: 2), LyricLine(time: 4, text: "Deux", end: 5), LyricLine(time: 5.1, text: "Trois", end: 6),
        ], duration: 7).cues
        #expect(cues.map(\.show) == [0, 3.5, cues[1].line.end])
        #expect(cues.allSatisfy { $0.show <= $0.line.start })
    }

    @Test func addsBreaksOnlyInLongGaps() {
        let long = timeline([LyricLine(time: 10, text: "Un", end: 11), LyricLine(time: 30, text: "Deux", end: 31)], duration: 32)
        #expect(long.cues.map(\.isBreak) == [true, false, true, false])
        let short = timeline([LyricLine(time: 1, text: "Un", end: 2), LyricLine(time: 4, text: "Deux", end: 5)], duration: 6)
        #expect(short.cues.map(\.isBreak) == [false, false])
    }

    @Test func balancesChunksWithoutCuttingWords() {
        let cue = timeline([LyricLine(time: 0, text: "Puis une autre qui suit la mesure", end: 3)]).cues[0]
        #expect(cue.chunks.map(\.text) == ["Puis une autre qui", "suit la mesure"])
        #expect(cue.chunks[1].show <= cue.chunks[1].start)
        #expect(cue.chunks[0].halves.map(\.text) == ["Puis une", "autre qui"])
    }

    @Test func startsEmptyThenFills() throws {
        let timeline = timeline([LyricLine(time: 0, text: "Un deux trois", end: 3)])
        let appearing = try #require(timeline.frame(at: 0))
        #expect(appearing.rowsWindow.until == 0)
        let singing = try #require(timeline.frame(at: 0.3))
        #expect(singing.rowsWindow.from == 0.3 && singing.rowsWindow.until > 0.3)
    }

    @Test func coversEveryWordWithoutLongAnimations() {
        let timeline = timeline([LyricLine(time: 0, text: "Un vers assez long pour durer", end: 8)])
        var position = 0.0
        while let next = timeline.nextEvent(after: position), next < timeline.cues[0].line.end {
            #expect(next - position <= 1.001)
            #expect(timeline.frame(at: position)!.rowsWindow.until >= next || position == 0)
            position = next
        }
    }

    @Test func findsNearestStart() {
        let timeline = timeline([LyricLine(time: 1, text: "Un", end: 2), LyricLine(time: 4, text: "Deux", end: 5)])
        #expect(timeline.nearestStart(to: 3.2) == 4)
    }
}

struct PlaybackClockTests {
    private let origin = Date(timeIntervalSince1970: 1_000)

    @Test func ignoresOneLateReading() {
        var clock = PlaybackClock()
        for (second, error) in [(0, 0.0), (2, 0.01), (4, 0.2), (6, 0.0), (8, -0.01)] {
            _ = clock.update(.init(isPlaying: true, position: Double(second) + 10 - error, date: origin + Double(second)))
        }
        #expect(clock.isSettled)
        #expect(abs(clock.position(at: origin + 10) - 20) < 0.02)
    }

    @Test func followsSeeksImmediately() {
        var clock = PlaybackClock()
        _ = clock.update(.init(isPlaying: true, position: 10, date: origin))
        let stayed = clock.update(.init(isPlaying: true, position: 12, date: origin + 2))
        let jumped = clock.update(.init(isPlaying: true, position: 90, date: origin + 4))
        #expect(!stayed && jumped)
        #expect(clock.position(at: origin + 5) == 91)
    }

    @Test func stopsWhilePaused() {
        var clock = PlaybackClock()
        _ = clock.update(.init(isPlaying: false, position: 30, date: origin))
        #expect(clock.position(at: origin + 50) == 30)
    }
}

struct LyricsSelectionTests {
    private let track = Track(title: "Titre", artist: "A", album: "", duration: 100)

    private func entry(_ offset: Double, words: Bool = false, duration: Double = 100, id: String) -> LyricsEntry {
        let times = [10, 20, 30].map { Int((Double($0) + offset) * 1000) }
        let lines = zip(["Un", "Deux", "Trois"], times).map { "- text: \($0)\n  start_ms: \($1)" }.joined(separator: "\n")
        return LyricsEntry(trackName: "Titre", duration: duration, hasWordSync: words, lyricsfile: "version: '\(id)'\nlines:\n\(lines)")
    }

    @Test func prefersTheMajorityTiming() {
        let best = LyricsService.best(of: [entry(3, id: "faux"), entry(0, id: "a"), entry(0.05, id: "b")], for: track)
        #expect(best?.lyricsfile?.contains("faux") == false)
    }

    @Test func prefersWordTimingWhenItAgrees() {
        let best = LyricsService.best(of: [entry(0, id: "a"), entry(0, id: "b"), entry(0.1, words: true, id: "mots")], for: track)
        #expect(best?.hasWordSync == true)
    }

    @Test func rejectsOtherVersions() {
        #expect(LyricsService.best(of: [entry(0, duration: 120, id: "a")], for: track) == nil)
    }
}
