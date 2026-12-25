import Foundation
import Testing

struct LyricsEntryTests {
    private let track = Track(title: "Title", artist: "Artist", album: "", duration: 100)

    private func entry(_ id: String, shift: Double = 0, words: Bool = false, duration: Double = 100) -> LyricsEntry {
        let lines = [("One", 10.0), ("Two", 20), ("Three", 30)]
            .map { "- text: \($0)\n  start_ms: \(Int(($1 + shift) * 1000))" }
            .joined(separator: "\n")
        return LyricsEntry(
            trackName: "Title", duration: duration, hasWordSync: words, lyricsfile: "version: '\(id)'\nlines:\n\(lines)"
        )
    }

    @Test func prefersTheMajorityTiming() throws {
        let best = LyricsEntry.best(of: [entry("wrong", shift: 3), entry("a"), entry("b", shift: 0.05)], for: track)
        #expect(try #require(best?.lyricsfile).contains("wrong") == false)
    }

    @Test func prefersWordTimingWhenItAgrees() {
        let best = LyricsEntry.best(of: [entry("a"), entry("b"), entry("words", shift: 0.1, words: true)], for: track)
        #expect(best?.hasWordSync == true)
    }

    @Test func rejectsOtherVersions() {
        #expect(LyricsEntry.best(of: [entry("a", duration: 120)], for: track) == nil)
    }
}

struct TextMatchingTests {
    @Test func simplifiesTitles() {
        #expect("Title (feat. Someone)".simplifiedTitle == "Title")
        #expect("Title - Remastered 2011".simplifiedTitle == "Title")
        #expect("Title (Part 2)".simplifiedTitle == "Title (Part 2)")
    }

    @Test func comparesWithoutCaseAccentsOrPunctuation() {
        #expect("Déjà Vu!".comparisonKey == "deja vu".comparisonKey)
    }
}
