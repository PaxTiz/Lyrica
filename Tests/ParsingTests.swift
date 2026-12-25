import Foundation
import Testing

struct LRCTests {
    @Test func parsesTimestampsAndSkipsMetadata() {
        let lines = LRC.parse("[ar:Artist]\n[00:01.50] Hello\n[01:02.25]World\n")
        #expect(lines == [LyricLine(time: 1.5, text: "Hello"), LyricLine(time: 62.25, text: "World")])
    }

    @Test func repeatsLinesWithSeveralTimestampsInOrder() {
        let lines = LRC.parse("[00:10.00][00:30.00]Chorus\n[00:20.00]Verse")
        #expect(lines.map(\.text) == ["Chorus", "Verse", "Chorus"])
    }

    @Test func keepsEmptyLinesAsBreaks() {
        #expect(LRC.parse("[00:05.00]") == [LyricLine(time: 5, text: "")])
    }

    @Test func appliesOffset() {
        #expect(LRC.parse("[offset:+500]\n[00:02.00]One").first?.time == 1.5)
    }
}

struct LyricsfileTests {
    private let source = """
        version: '1.0'
        metadata:
          title: Title
        lines:
        - text: It's déjà vu
          start_ms: 1000
          end_ms: 2500
          words:
          - text: 'It''s '
            start_ms: 1000
          - text: "d\\u00e9"
            start_ms: 1500
          - text: 'jà '
            start_ms: 1800
          - text: vu
            start_ms: 2000
        - text: 'No words'
          start_ms: 4000
          end_ms: 5000
        plain: |-
          - text: trap
        """

    @Test func readsLinesAndWords() {
        let lines = LyricLine.parse(source)
        #expect(lines.map(\.text) == ["It's déjà vu", "No words"])
        #expect(lines[0].time == 1 && lines[0].end == 2.5)
        #expect(lines[0].words == [
            .init(text: "It's ", time: 1), .init(text: "dé", time: 1.5), .init(text: "jà ", time: 1.8), .init(text: "vu", time: 2),
        ])
        #expect(lines[1].words.isEmpty)
    }

    @Test func keepsSyllablesInTheSameWord() {
        let timeline = Timeline(lines: LyricLine.parse(source), duration: 6, chunkLength: 20, rowLength: 30)
        let line = timeline.cues[0].line
        #expect(line.text == "It's déjà vu")
        #expect(line.tokens.count == 3)
        #expect(line.parts.map(\.upTo) == [4, 7, 9, 12])
        #expect(line.parts.last?.end == 2.5)
    }
}
