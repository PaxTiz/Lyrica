import Foundation

struct LyricsEntry: Decodable {
    var trackName: String?
    var duration: Double?
    var instrumental: Bool?
    var hasWordSync: Bool?
    var lyricsfile: String?
    var syncedLyrics: String?

    var source: String? {
        [lyricsfile, syncedLyrics].compactMap(\.self).first { source in
            LyricLine.parse(source).contains { !$0.text.isEmpty && $0.time > 0 }
        }
    }

    /// The entry whose timing agrees best with the others, with a preference for word timing.
    static func best(of entries: [LyricsEntry], for track: Track) -> LyricsEntry? {
        let candidates = entries.filter { $0.isSameVersion(as: track) }.compactMap { entry in
            entry.lineTimes.map { (entry: entry, times: $0) }
        }
        let scores = candidates.indices.map { index in
            let (entry, times) = candidates[index]
            let others = candidates.indices.filter { $0 != index }.map { candidates[$0].times }
            let distance = track.duration > 0 ? abs((entry.duration ?? track.duration) - track.duration) : 0
            return agreement(of: times, with: others) + (entry.hasWordSync == true ? 0.5 : 0) - distance * 0.05
        }
        return candidates.indices.max { scores[$0] < scores[$1] }.map { candidates[$0].entry }
    }

    /// Another version of the song would shift all the lyrics.
    private func isSameVersion(as track: Track) -> Bool {
        if track.duration > 0, let duration, abs(duration - track.duration) > 2.5 { return false }
        guard let trackName else { return true }
        let title = track.title.simplifiedTitle.comparisonKey
        return trackName.comparisonKey.contains(title) || title.contains(trackName.simplifiedTitle.comparisonKey)
    }

    private var lineTimes: [String: [TimeInterval]]? {
        guard let source else { return nil }
        let lines = LyricLine.parse(source).filter { !$0.text.isEmpty }
        return Dictionary(grouping: lines, by: \.text.comparisonKey).mapValues { $0.map(\.time) }
    }

    private static func agreement(of times: [String: [TimeInterval]], with others: [[String: [TimeInterval]]]) -> Double {
        let count = times.values.reduce(0) { $0 + $1.count }
        guard count > 0, !others.isEmpty else { return 0 }
        let shares = others.map { other in
            let matches = times.reduce(0) { matches, line in
                let candidates = other[line.key] ?? []
                return matches + line.value.filter { time in candidates.contains { abs($0 - time) <= 0.25 } }.count
            }
            return Double(matches) / Double(count)
        }
        return shares.reduce(0, +) / Double(others.count)
    }
}
