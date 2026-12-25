import Foundation

/// `[mm:ss.xx] text`, where a line can have several timestamps.
enum LRC {
    static func parse(_ source: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var offset: TimeInterval = 0

        for rawLine in source.split(whereSeparator: \.isNewline) {
            var rest = Substring(rawLine.trimmingCharacters(in: .whitespaces))
            var times: [TimeInterval] = []

            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[..<close].dropFirst()
                if let time = timestamp(tag) {
                    times.append(time)
                } else if let milliseconds = offsetValue(tag) {
                    offset = milliseconds / 1000
                } else {
                    break
                }
                rest = rest[close...].dropFirst()
            }

            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { LyricLine(time: $0, text: text) }
        }

        // A positive offset makes the lyrics appear sooner.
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

    private static func offsetValue(_ tag: Substring) -> Double? {
        guard tag.lowercased().hasPrefix("offset:") else { return nil }
        return Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces))
    }
}
