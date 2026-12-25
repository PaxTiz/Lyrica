import Foundation

struct LyricLine: Equatable, Sendable {
    var time: TimeInterval
    var text: String
}

/// Texte et intervalle pendant lequel il est chanté, en secondes depuis le début du morceau.
struct TimedText: Equatable, Sendable {
    var text: String
    var start: TimeInterval
    var end: TimeInterval
}

/// À partir de `start`, le remplissage progresse jusqu'à `fillTo` en `duration` secondes.
struct FillStep: Equatable, Sendable {
    var start: TimeInterval
    var fillTo: TimeInterval
    var duration: TimeInterval
}

enum LRC {
    /// Lit le format LRC : `[mm:ss.xx] texte`, avec plusieurs horodatages possibles par ligne.
    static func parse(_ source: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var offset: TimeInterval = 0

        for rawLine in source.split(whereSeparator: \.isNewline) {
            var rest = Substring(rawLine.trimmingCharacters(in: .whitespaces))
            var times: [TimeInterval] = []

            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = timestamp(tag) {
                    times.append(time)
                } else if tag.lowercased().hasPrefix("offset:"),
                          let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    // Un offset positif fait apparaître les paroles plus tôt.
                    offset = ms / 1000
                } else {
                    break
                }
                rest = rest[rest.index(after: close)...]
            }

            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { LyricLine(time: $0, text: text) }
        }

        return lines
            .map { LyricLine(time: max(0, $0.time - offset), text: $0.text) }
            .sorted { $0.time < $1.time }
    }

    /// Index de la ligne chantée à `position`, ou `nil` avant la première ligne.
    static func index(at position: TimeInterval, in lines: [LyricLine]) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= position { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    /// Découpe un vers trop long en morceaux équilibrés, sans couper les mots.
    static func chunks(_ text: String, maxLength: Int) -> [String] {
        guard text.count > maxLength else { return [text] }
        let count = wrap(text, width: maxLength).count
        // Largeur la plus étroite qui garde le même nombre de morceaux : évite un dernier mot isolé.
        let width = (text.count / count...maxLength).first { wrap(text, width: $0).count == count }
        return wrap(text, width: width ?? maxLength)
    }

    private static func wrap(_ text: String, width: Int) -> [String] {
        text.split(separator: " ").reduce(into: []) { chunks, word in
            if let last = chunks.last, last.count + 1 + word.count <= width {
                chunks[chunks.count - 1] = "\(last) \(word)"
            } else {
                chunks.append(String(word))
            }
        }
    }

    /// Étapes d'animation du remplissage. Chaque segment apparaît vide (étape sans remplissage),
    /// puis se remplit par étapes courtes : le système limite la durée des animations.
    static func fillSteps(for segments: [TimedText], appearance: TimeInterval = 0.3, maximum: TimeInterval = 1.8)
        -> [FillStep] {
        let starts = Set(segments.map(\.start))
        let bounds = Set(segments.flatMap { [$0.start, $0.end] }).sorted()
        return zip(bounds, bounds.dropFirst()).flatMap { start, end -> [FillStep] in
            var steps: [FillStep] = []
            var cursor = start
            if starts.contains(start), end - start > appearance {
                steps.append(FillStep(start: start, fillTo: start, duration: 0))
                cursor += appearance
            }
            let count = max(1, Int(((end - cursor) / maximum).rounded(.up)))
            let duration = (end - cursor) / Double(count)
            return steps + (0..<count).map {
                FillStep(start: cursor + Double($0) * duration, fillTo: cursor + Double($0 + 1) * duration, duration: duration)
            }
        }
    }

    /// Durée probable du chant d'un vers. LRC ne donne que son début : on l'estime d'après sa
    /// longueur, sans dépasser le vers suivant.
    static func singingDuration(of text: String, until gap: TimeInterval) -> TimeInterval {
        max(0.3, min(gap * 0.95, 1.2 + Double(text.count) * 0.12))
    }

    /// Répartit un vers en segments chantés l'un après l'autre, au prorata de leur longueur.
    static func segments(_ text: String, start: TimeInterval, duration: TimeInterval, maxLength: Int) -> [TimedText] {
        time(chunks(text, maxLength: maxLength), start: start, duration: duration)
    }

    /// Coupe un segment en deux au mot le plus proche de `ratio`. Un seul élément si c'est impossible.
    static func halves(of segment: TimedText, ratio: Double) -> [TimedText] {
        let words = segment.text.split(separator: " ")
        guard words.count > 1 else { return [segment] }
        let target = Double(segment.text.count) * ratio
        let cut = (1..<words.count).min { left, right in
            abs(Double(words[..<left].joined(separator: " ").count) - target)
                < abs(Double(words[..<right].joined(separator: " ").count) - target)
        }!
        let parts = [words[..<cut].joined(separator: " "), words[cut...].joined(separator: " ")]
        return time(parts, start: segment.start, duration: segment.end - segment.start)
    }

    /// Ajoute une ligne vide là où le chant s'arrête longtemps, pour ne pas laisser un vers figé.
    static func insertingBreaks(in lines: [LyricLine], minimum: TimeInterval = 5) -> [LyricLine] {
        var result: [LyricLine] = []
        for (index, line) in lines.enumerated() {
            result.append(line)
            guard !line.text.isEmpty, index + 1 < lines.count else { continue }
            let next = lines[index + 1]
            let end = line.time + singingDuration(of: line.text, until: next.time - line.time) + 1.5
            if !next.text.isEmpty, next.time - end >= minimum {
                result.append(LyricLine(time: end, text: ""))
            }
        }
        return result
    }

    private static func time(_ parts: [String], start: TimeInterval, duration: TimeInterval) -> [TimedText] {
        let total = Double(max(parts.reduce(0) { $0 + $1.count }, 1))
        var cursor = start
        return parts.map { part in
            let end = cursor + duration * Double(part.count) / total
            defer { cursor = end }
            return TimedText(text: part, start: cursor, end: end)
        }
    }

    private static func timestamp(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Int(parts[0]), minutes >= 0,
              let seconds = Double(parts[1]), seconds >= 0 else { return nil }
        return Double(minutes) * 60 + seconds
    }
}
