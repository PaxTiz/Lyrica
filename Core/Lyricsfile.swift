import Foundation

/// LRCLIB's YAML format, with word timing. Only the `lines` section is read: its layout never varies,
/// so a full YAML parser is not needed.
enum Lyricsfile {
    static func parse(_ source: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var isInLines = false

        for row in source.split(whereSeparator: \.isNewline) {
            if row.first != " ", row.first != "-" {
                isInLines = row.hasPrefix("lines:")
                continue
            }
            guard isInLines else { continue }

            let indent = row.prefix { $0 == " " }.count
            var content = row.dropFirst(indent)
            let isItem = content.hasPrefix("- ")
            if isItem { content = content.dropFirst(2) }
            guard let colon = content.firstIndex(of: ":") else { continue }
            let key = content[..<colon]
            let value = content[colon...].dropFirst().drop { $0 == " " }

            if indent == 0, isItem, key == "text" {
                lines.append(LyricLine(time: 0, text: scalar(value).trimmingCharacters(in: .whitespaces)))
                continue
            }
            guard let line = lines.indices.last else { continue }
            switch (indent, isItem, key) {
            case (2, false, "start_ms"):
                lines[line].time = seconds(value)
            case (2, false, "end_ms"):
                lines[line].end = seconds(value)
            case (2, true, "text"):
                lines[line].words.append(.init(text: scalar(value), time: 0))
            case (4, false, "start_ms"):
                guard let word = lines[line].words.indices.last else { continue }
                lines[line].words[word].time = seconds(value)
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
        let content = String(value.dropFirst().dropLast())
        switch quote {
        case "'": return content.replacing("''", with: "'")
        case "\"": return (try? JSONDecoder().decode(String.self, from: Data(value.utf8))) ?? content
        default: return String(value)
        }
    }
}
