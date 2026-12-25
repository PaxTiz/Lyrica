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

    @Test func simplifiesTitles() {
        #expect(LyricsService.simplified("Titre (feat. Quelqu'un)") == "Titre")
        #expect(LyricsService.simplified("Titre - Remastered 2011") == "Titre")
        #expect(LyricsService.simplified("Titre (Partie 2)") == "Titre (Partie 2)")
    }
}

struct LyricsfileTests {
    private let source = """
        version: '1.0'
        metadata:
          title: Titre
        lines:
        - text: C'est l'été
          start_ms: 1000
          end_ms: 2500
          words:
          - text: 'C''est '
            start_ms: 1000
          - text: l'é
            start_ms: 1500
          - text: "t\\u00e9"
            start_ms: 1800
        - text: 'Sans mots'
          start_ms: 4000
          end_ms: 5000
        plain: |-
          - text: piège
        """

    @Test func readsLinesAndWords() {
        let lines = LyricLine.parse(source)
        #expect(lines.map(\.text) == ["C'est l'été", "Sans mots"])
        #expect(lines[0].time == 1 && lines[0].end == 2.5)
        #expect(lines[0].words == [.init(text: "C'est ", time: 1), .init(text: "l'é", time: 1.5), .init(text: "té", time: 1.8)])
        #expect(lines[1].words.isEmpty)
    }

    @Test func keepsSyllablesInTheSameWord() {
        let timeline = Timeline(lines: LyricLine.parse(source), duration: 6, chunkLength: 20, rowLength: 30)
        let line = timeline.cues[0].line
        #expect(line.text == "C'est l'été")
        #expect(line.tokens.count == 2)
        #expect(line.parts.map(\.upTo) == [5, 9, 11])
        #expect(line.parts.last?.end == 2.5)
    }
}
