import Foundation

struct TimedSegment {
    /// The fill reaches character `upTo` between `start` and `end`.
    struct Part {
        var upTo: Int
        var start: TimeInterval
        var end: TimeInterval
    }

    /// A whole word, which can have several timed syllables.
    struct Token {
        var text: String
        var parts: [Part]
    }

    var tokens: [Token]
    var show: TimeInterval

    var text: String { tokens.map(\.text).joined(separator: " ") }
    var start: TimeInterval { tokens.first?.parts.first?.start ?? show }
    var end: TimeInterval { tokens.last?.parts.last?.end ?? show }

    /// Parts of every token, with `upTo` counted from the start of `text`.
    var parts: [Part] {
        var offset = 0
        return tokens.flatMap { token in
            defer { offset += token.text.count + 1 }
            return token.parts.map { Part(upTo: offset + $0.upTo, start: $0.start, end: $0.end) }
        }
    }
}

// MARK: - Creation

extension TimedSegment {
    static let breakText = "● ● ●"

    init?(line: LyricLine, limit: TimeInterval) {
        let tokens = Self.timedTokens(line, limit: limit) ?? Self.estimatedTokens(line, limit: limit)
        guard !tokens.isEmpty else { return nil }
        self.init(tokens: tokens, show: line.time)
    }

    init(breakFrom start: TimeInterval, to end: TimeInterval) {
        let dots = Self.breakText.split(separator: " ")
        let step = max(end - start, 0.3) / Double(dots.count)
        let tokens = dots.enumerated().map { index, dot in
            let dotStart = start + step * Double(index)
            return Token(text: String(dot), parts: [Part(upTo: 1, start: dotStart, end: dotStart + step)])
        }
        self.init(tokens: tokens, show: start)
    }

    private static func timedTokens(_ line: LyricLine, limit: TimeInterval) -> [Token]? {
        let joined = line.words.map(\.text).joined()
        guard !line.words.isEmpty, joined.split(separator: " ") == line.text.split(separator: " ") else { return nil }

        var tokens: [Token] = []
        var startsToken = true
        for (index, word) in line.words.enumerated() {
            let text = word.text.trimmingCharacters(in: .whitespaces)
            if word.text.first == " " { startsToken = true }
            if !text.isEmpty {
                let isLast = index + 1 == line.words.count
                let next = isLast ? line.end ?? limit : line.words[index + 1].time
                // A silence between two words must not stretch the first one.
                let longest = isLast ? 4 : 0.35 + Double(text.count) * 0.15
                let end = max(word.time + 0.05, min(next, word.time + longest))

                var token = startsToken ? Token(text: "", parts: []) : tokens.removeLast()
                token.text += text
                token.parts.append(Part(upTo: token.text.count, start: word.time, end: end))
                tokens.append(token)
                startsToken = false
            }
            if word.text.last == " " { startsToken = true }
        }
        return tokens
    }

    private static func estimatedTokens(_ line: LyricLine, limit: TimeInterval) -> [Token] {
        let words = line.text.split(separator: " ")
        let gap = min(line.end ?? limit, limit) - line.time
        let duration = max(0.3, min(gap * 0.95, 1.2 + Double(line.text.count) * 0.12))
        let total = Double(max(words.reduce(0) { $0 + $1.count }, 1))
        var cursor = line.time
        return words.map { word in
            let end = cursor + duration * Double(word.count) / total
            defer { cursor = end }
            return Token(text: String(word), parts: [Part(upTo: word.count, start: cursor, end: end)])
        }
    }
}

// MARK: - Splitting

extension TimedSegment {
    var halves: [TimedSegment] {
        guard tokens.count > 1 else { return [self] }
        func length(_ count: Int) -> Int { tokens.prefix(count).reduce(-1) { $0 + $1.text.count + 1 } }
        let middle = length(tokens.count) / 2
        let cut = (1..<tokens.count).min { abs(length($0) - middle) < abs(length($1) - middle) }!
        return [tokens[..<cut], tokens[cut...]].map { TimedSegment(tokens: Array($0), show: show) }
    }

    func split(maxLength: Int) -> [TimedSegment] {
        let lengths = tokens.map(\.text.count)
        let count = Self.wrap(lengths, width: maxLength).count
        // The narrowest width that keeps the same number of pieces avoids leaving a last word alone.
        let narrowest = min(max(text.count / max(count, 1), 1), maxLength)
        let width = (narrowest...maxLength).first { Self.wrap(lengths, width: $0).count == count } ?? maxLength

        var pieces: [TimedSegment] = []
        for range in Self.wrap(lengths, width: width) {
            var piece = TimedSegment(tokens: Array(tokens[range]), show: show)
            if let previous = pieces.last { piece.show = max(previous.end, piece.start - 0.25) }
            pieces.append(piece)
        }
        return pieces
    }

    private static func wrap(_ lengths: [Int], width: Int) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var used = 0
        for (index, length) in lengths.enumerated() {
            if let last = ranges.last, used + 1 + length <= width {
                ranges[ranges.count - 1] = last.lowerBound..<index + 1
                used += 1 + length
            } else {
                ranges.append(index..<index + 1)
                used = length
            }
        }
        return ranges
    }
}
