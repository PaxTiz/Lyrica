import Foundation
import Testing

struct LRCTests {
    @Test func parsesTimestampsAndSkipsMetadata() {
        let lines = LRC.parse("[ar:Artiste]\n[00:01.50] Bonjour\n[01:02.25]Le monde\n")
        #expect(lines == [LyricLine(time: 1.5, text: "Bonjour"), LyricLine(time: 62.25, text: "Le monde")])
    }

    @Test func repeatsLinesWithSeveralTimestampsInOrder() {
        let lines = LRC.parse("[00:10.00][00:30.00]Refrain\n[00:20.00]Couplet")
        #expect(lines.map(\.text) == ["Refrain", "Couplet", "Refrain"])
    }

    @Test func keepsEmptyLinesAsBreaks() {
        #expect(LRC.parse("[00:05.00]") == [LyricLine(time: 5, text: "")])
    }

    @Test func appliesOffset() {
        #expect(LRC.parse("[offset:+500]\n[00:02.00]Un").first?.time == 1.5)
    }

    @Test func findsCurrentLine() {
        let lines = LRC.parse("[00:01.00]A\n[00:02.00]B\n[00:03.00]C")
        #expect(LRC.index(at: 0.5, in: lines) == nil)
        #expect(LRC.index(at: 1, in: lines) == 0)
        #expect(LRC.index(at: 2.9, in: lines) == 1)
        #expect(LRC.index(at: 99, in: lines) == 2)
        #expect(LRC.index(at: 1, in: []) == nil)
    }

    @Test func splitsLongLinesOnWords() {
        #expect(LRC.chunks("Court", maxLength: 10) == ["Court"])
        let text = "Celle-ci est nettement plus longue, pour voir où la barre des menus décide de couper"
        let chunks = LRC.chunks(text, maxLength: 38)
        #expect(chunks.joined(separator: " ") == text)
        #expect(chunks.allSatisfy { $0.count <= 38 })
    }

    @Test func spreadsSegmentsOverDuration() {
        let segments = LRC.segments("aaaa bbbb", start: 10, duration: 4, maxLength: 5)
        #expect(segments == [TimedText(text: "aaaa", start: 10, end: 12), TimedText(text: "bbbb", start: 12, end: 14)])
    }

    @Test func splitsInHalvesOnWords() {
        let halves = LRC.halves(of: TimedText(text: "un deux trois quatre", start: 0, end: 10), ratio: 0.45)
        #expect(halves.map(\.text) == ["un deux", "trois quatre"])
        #expect(halves[0].end == halves[1].start && halves[1].end == 10)
        #expect(LRC.halves(of: TimedText(text: "Seul", start: 0, end: 1), ratio: 0.5).count == 1)
    }

    @Test func balancesChunks() {
        #expect(LRC.chunks("Puis une autre qui suit la mesure", maxLength: 20) == ["Puis une autre qui", "suit la mesure"])
    }

    @Test func fillsByShortContiguousSteps() {
        let steps = LRC.fillSteps(for: [
            TimedText(text: "a", start: 0, end: 4), TimedText(text: "b", start: 4, end: 5),
        ])
        #expect(steps.first == FillStep(start: 0, fillTo: 0, duration: 0))
        #expect(steps.last?.fillTo == 5)
        #expect(steps.allSatisfy { $0.duration <= 1.8 })
        for (step, next) in zip(steps, steps.dropFirst()) where step.duration > 0 {
            #expect(abs(step.fillTo - next.start) < 0.001)
        }
    }

    @Test func addsBreaksOnlyInLongGaps() {
        let long = [LyricLine(time: 0, text: "Un vers"), LyricLine(time: 30, text: "Suite")]
        #expect(LRC.insertingBreaks(in: long).map(\.text) == ["Un vers", "", "Suite"])
        let short = [LyricLine(time: 0, text: "Un vers"), LyricLine(time: 4, text: "Suite")]
        #expect(LRC.insertingBreaks(in: short) == short)
    }

    @Test func simplifiesTitles() {
        #expect(LyricsService.simplified("Titre (feat. Quelqu'un)") == "Titre")
        #expect(LyricsService.simplified("Titre - Remastered 2011") == "Titre")
        #expect(LyricsService.simplified("Titre (Partie 2)") == "Titre (Partie 2)")
    }

    @Test func extrapolatesPositionOnlyWhilePlaying() {
        let track = Track(title: "T", artist: "A", album: "", duration: 100)
        let date = Date(timeIntervalSince1970: 0)
        var snapshot = PlayerSnapshot(track: track, isPlaying: true, position: 10, date: date)
        #expect(snapshot.position(at: date + 5) == 15)
        #expect(snapshot.position(at: date + 500) == 100)
        snapshot.isPlaying = false
        #expect(snapshot.position(at: date + 5) == 10)
    }
}
