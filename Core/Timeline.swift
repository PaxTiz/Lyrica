import Foundation

/// Texte affiché d'un bloc, avec le minutage de son remplissage.
struct TimedSegment: Equatable, Sendable {
    /// Le remplissage avance jusqu'au caractère `upTo` entre `start` et `end`.
    struct Part: Equatable, Sendable {
        var upTo: Int
        var start: TimeInterval
        var end: TimeInterval
    }

    /// Mot entier, éventuellement composé de plusieurs syllabes minutées.
    struct Token: Equatable, Sendable {
        var text: String
        var parts: [Part]
    }

    var tokens: [Token]
    /// Moment où le segment apparaît, un peu avant d'être chanté.
    var show: TimeInterval

    var text: String { tokens.map(\.text).joined(separator: " ") }
    var start: TimeInterval { tokens.first?.parts.first?.start ?? show }
    var end: TimeInterval { tokens.last?.parts.last?.end ?? show }

    /// Parties repérées depuis le début du segment, espaces compris.
    var parts: [Part] {
        var offset = 0
        return tokens.flatMap { token in
            defer { offset += token.text.count + 1 }
            return token.parts.map { Part(upTo: offset + $0.upTo, start: $0.start, end: $0.end) }
        }
    }

    /// Coupe en deux au mot le plus proche du milieu. Un seul élément si c'est impossible.
    var halves: [TimedSegment] {
        guard tokens.count > 1 else { return [self] }
        func length(_ count: Int) -> Int { tokens.prefix(count).reduce(-1) { $0 + $1.text.count + 1 } }
        let middle = length(tokens.count) / 2
        let cut = (1..<tokens.count).min { abs(length($0) - middle) < abs(length($1) - middle) }!
        return [TimedSegment(tokens: Array(tokens[..<cut]), show: show),
                TimedSegment(tokens: Array(tokens[cut...]), show: show)]
    }
}

/// Un vers, ou un passage sans paroles, prêt à afficher.
struct Cue: Equatable, Sendable {
    var id: Int
    var isBreak: Bool
    var line: TimedSegment
    /// Lignes de la vue étendue.
    var rows: [TimedSegment]
    /// Morceaux successifs de la barre des menus.
    var chunks: [TimedSegment]
    /// Instants où l'affichage doit être mis à jour.
    var events: [TimeInterval]

    var text: String { line.text }
    var show: TimeInterval { line.show }
}

/// Déroulé complet des paroles d'un morceau.
struct Timeline: Equatable, Sendable {
    /// Intervalle pendant lequel programmer les animations. Rien ne démarre après `until`.
    struct Window: Codable, Hashable, Sendable {
        var from: TimeInterval
        var until: TimeInterval
    }

    struct Frame: Equatable, Sendable {
        var cue: Cue
        var chunk: TimedSegment
        var rowsWindow: Window
        var chunkWindow: Window
    }

    static let breakText = "● ● ●"
    /// Avance maximale à l'apparition d'un vers, pour avoir le temps de le lire.
    private static let anticipation: TimeInterval = 0.5
    /// Un segment doit s'afficher vide avant que macOS puisse animer son remplissage.
    private static let appearance: TimeInterval = 0.3
    /// macOS limite la durée des animations à environ 2 s, délai compris.
    private static let maximumStep: TimeInterval = 1
    private static let minimumBreak: TimeInterval = 4

    private(set) var cues: [Cue] = []

    init(lines: [LyricLine], duration: TimeInterval, chunkLength: Int, rowLength: Int) {
        let sung = Self.sungSegments(lines, duration: duration)
        var segments: [(segment: TimedSegment, isBreak: Bool)] = []
        var previousEnd: TimeInterval = 0
        for var segment in sung {
            let pause = segment.start - previousEnd
            segment.show = segments.isEmpty && pause < Self.minimumBreak ? 0
                : max(previousEnd, segment.start - Self.anticipation)
            if pause >= Self.minimumBreak {
                let start = segments.isEmpty ? 0 : previousEnd + 0.8
                segments.append((Self.breakSegment(from: start, to: segment.show), true))
            }
            segments.append((segment, false))
            previousEnd = segment.end
        }
        if let last = segments.last, duration - last.segment.end >= Self.minimumBreak {
            segments.append((Self.breakSegment(from: last.segment.end + 0.8, to: duration), true))
        }

        cues = segments.enumerated().map { index, item in
            let next = index + 1 < segments.count ? segments[index + 1].segment.show : max(duration, item.segment.end)
            let chunks = Self.split(item.segment, maxLength: chunkLength)
            return Cue(
                id: index,
                isBreak: item.isBreak,
                line: item.segment,
                rows: Self.split(item.segment, maxLength: rowLength),
                chunks: chunks,
                events: Self.events(shows: chunks.map(\.show), end: item.segment.end, next: next)
            )
        }
    }

    // MARK: Lecture

    func index(at position: TimeInterval) -> Int? {
        guard !cues.isEmpty else { return nil }
        return max(0, (cues.firstIndex { $0.show > position } ?? cues.count) - 1)
    }

    func frame(at position: TimeInterval) -> Frame? {
        guard let index = index(at: position) else { return nil }
        let cue = cues[index]
        let chunk = cue.chunks.last { $0.show <= position } ?? cue.chunks[0]
        let from = cue.events.last { $0 <= position } ?? cue.show
        // Léger chevauchement : la mise à jour suivante peut arriver un peu tard.
        let until = (cue.events.first { $0 > position } ?? from + Self.maximumStep) + 0.15
        func window(_ show: TimeInterval) -> Window {
            Window(from: from, until: from - show < Self.appearance - 0.001 ? show : until)
        }
        return Frame(cue: cue, chunk: chunk, rowsWindow: window(cue.show), chunkWindow: window(chunk.show))
    }

    func nextEvent(after position: TimeInterval) -> TimeInterval? {
        guard let index = index(at: position) else { return nil }
        let next = index + 1 < cues.count ? cues[index + 1].show : nil
        return [cues[index].events.first { $0 > position }, next].compactMap(\.self).min()
    }

    /// Vers dont le début est le plus proche de `position`.
    func nearestStart(to position: TimeInterval) -> TimeInterval? {
        cues.filter { !$0.isBreak }.map(\.line.start).min { abs($0 - position) < abs($1 - position) }
    }

    // MARK: Construction

    private static func events(shows: [TimeInterval], end: TimeInterval, next: TimeInterval) -> [TimeInterval] {
        let fixed = Set(shows + shows.map { $0 + appearance }).filter { $0 < next }.sorted()
        let last = max(fixed.last ?? 0, min(end, next))
        return zip(fixed, fixed.dropFirst() + [last]).flatMap { start, stop in
            let count = max(1, Int(((stop - start) / maximumStep).rounded(.up)))
            return (0..<count).map { start + (stop - start) * Double($0) / Double(count) }
        }
    }

    private static func breakSegment(from start: TimeInterval, to end: TimeInterval) -> TimedSegment {
        let dots = breakText.split(separator: " ").map(String.init)
        let step = max(end - start, 0.3) / Double(dots.count)
        return TimedSegment(tokens: dots.enumerated().map { index, dot in
            let start = start + step * Double(index)
            return .init(text: dot, parts: [.init(upTo: 1, start: start, end: start + step)])
        }, show: start)
    }

    private static func sungSegments(_ lines: [LyricLine], duration: TimeInterval) -> [TimedSegment] {
        lines.enumerated().compactMap { index, line in
            guard !line.text.isEmpty else { return nil }
            let next = lines.dropFirst(index + 1).first { $0.time > line.time }?.time
            let limit = max(next ?? max(duration, line.time + 5), line.time + 0.3)
            let tokens = timedTokens(line, limit: limit) ?? estimatedTokens(line, limit: limit)
            return tokens.isEmpty ? nil : TimedSegment(tokens: tokens, show: line.time)
        }
    }

    /// Mots minutés par la source. `nil` s'ils manquent ou ne correspondent pas au vers.
    private static func timedTokens(_ line: LyricLine, limit: TimeInterval) -> [TimedSegment.Token]? {
        let joined = line.words.map(\.text).joined()
        guard !line.words.isEmpty,
              joined.split(separator: " ") == line.text.split(separator: " ") else { return nil }

        var tokens: [TimedSegment.Token] = []
        var startsToken = true
        for (index, word) in line.words.enumerated() {
            let text = word.text.trimmingCharacters(in: .whitespaces)
            if word.text.first == " " { startsToken = true }
            if !text.isEmpty {
                let isLast = index + 1 == line.words.count
                let next = isLast ? line.end ?? limit : line.words[index + 1].time
                // Un silence entre deux mots ne doit pas étirer le premier.
                let longest = isLast ? 4 : 0.35 + Double(text.count) * 0.15
                let end = max(word.time + 0.05, min(next, word.time + longest))
                if startsToken || tokens.isEmpty { tokens.append(.init(text: "", parts: [])) }
                tokens[tokens.count - 1].text += text
                tokens[tokens.count - 1].parts.append(
                    .init(upTo: tokens[tokens.count - 1].text.count, start: word.time, end: end)
                )
                startsToken = false
            }
            if word.text.last == " " { startsToken = true }
        }
        return tokens
    }

    /// Sans mots minutés, le temps est réparti selon la longueur des mots.
    private static func estimatedTokens(_ line: LyricLine, limit: TimeInterval) -> [TimedSegment.Token] {
        let words = line.text.split(separator: " ").map(String.init)
        let gap = min(line.end ?? limit, limit) - line.time
        let duration = max(0.3, min(gap * 0.95, 1.2 + Double(line.text.count) * 0.12))
        let total = Double(max(words.reduce(0) { $0 + $1.count }, 1))
        var cursor = line.time
        return words.map { word in
            let end = cursor + duration * Double(word.count) / total
            defer { cursor = end }
            return .init(text: word, parts: [.init(upTo: word.count, start: cursor, end: end)])
        }
    }

    /// Découpe un vers en morceaux équilibrés, sans couper les mots.
    static func split(_ segment: TimedSegment, maxLength: Int) -> [TimedSegment] {
        let lengths = segment.tokens.map(\.text.count)
        let count = wrap(lengths, width: maxLength).count
        // Largeur la plus étroite qui garde le même nombre de morceaux : évite un dernier mot isolé.
        let narrowest = min(max(segment.text.count / max(count, 1), 1), maxLength)
        let width = (narrowest...maxLength).first { wrap(lengths, width: $0).count == count } ?? maxLength

        var pieces: [TimedSegment] = []
        for range in wrap(lengths, width: width) {
            var piece = TimedSegment(tokens: Array(segment.tokens[range]), show: segment.show)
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
