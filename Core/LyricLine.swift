import Foundation

struct LyricLine: Equatable {
    /// `text` includes the space that follows the word, if any.
    struct Word: Equatable {
        var text: String
        var time: TimeInterval
    }

    var time: TimeInterval
    var text: String
    var end: TimeInterval?
    var words: [Word] = []

    static func parse(_ source: String) -> [LyricLine] {
        source.hasPrefix("version:") ? Lyricsfile.parse(source) : LRC.parse(source)
    }
}
