import Foundation

/// Un vers, avec ses mots minutés quand la source les fournit.
struct LyricLine: Equatable, Sendable {
    /// Partie de texte et moment où elle est chantée. L'espace éventuel est inclus dans le texte.
    struct Word: Equatable, Sendable {
        var text: String
        var time: TimeInterval
    }

    var time: TimeInterval
    var text: String
    var end: TimeInterval?
    var words: [Word] = []

    /// Lit une source Lyricsfile ou LRC.
    static func parse(_ source: String) -> [LyricLine] {
        source.hasPrefix("version:") ? Lyricsfile.parse(source) : LRC.parse(source)
    }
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

    private static func timestamp(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Int(parts[0]), minutes >= 0,
              let seconds = Double(parts[1]), seconds >= 0 else { return nil }
        return Double(minutes) * 60 + seconds
    }
}

/// Format YAML de LRCLIB, avec les mots minutés. Seule la section `lines` est lue : sa forme est
/// toujours la même, ce qui évite une dépendance à une bibliothèque YAML.
enum Lyricsfile {
    static func parse(_ source: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var isInLines = false

        for raw in source.split(whereSeparator: \.isNewline) {
            guard let first = raw.first else { continue }
            if first != " ", first != "-" {
                isInLines = raw.hasPrefix("lines:")
                continue
            }
            guard isInLines else { continue }

            let indent = raw.prefix { $0 == " " }.count
            var content = raw.dropFirst(indent)
            let isItem = content.hasPrefix("- ")
            if isItem { content = content.dropFirst(2) }
            guard let colon = content.firstIndex(of: ":") else { continue }
            let key = content[..<colon]
            let value = content[content.index(after: colon)...].drop { $0 == " " }

            switch (indent, isItem, key) {
            case (0, true, "text"):
                lines.append(LyricLine(time: 0, text: scalar(value).trimmingCharacters(in: .whitespaces)))
            case (2, true, "text") where !lines.isEmpty:
                lines[lines.count - 1].words.append(.init(text: scalar(value), time: 0))
            case (2, false, "start_ms") where !lines.isEmpty:
                lines[lines.count - 1].time = seconds(value)
            case (2, false, "end_ms") where !lines.isEmpty:
                lines[lines.count - 1].end = seconds(value)
            case (4, false, "start_ms"):
                guard let word = lines.last?.words.indices.last else { continue }
                lines[lines.count - 1].words[word].time = seconds(value)
            default:
                continue
            }
        }
        return lines.sorted { $0.time < $1.time }
    }

    private static func seconds(_ value: Substring) -> TimeInterval {
        (Double(value) ?? 0) / 1000
    }

    private static func scalar(_ value: Substring) -> String {
        guard value.count >= 2, let quote = value.first, value.last == quote else { return String(value) }
        switch quote {
        case "'": return String(value.dropFirst().dropLast()).replacing("''", with: "'")
        case "\"": return (try? JSONDecoder().decode(String.self, from: Data(value.utf8))) ?? String(value.dropFirst().dropLast())
        default: return String(value)
        }
    }
}
