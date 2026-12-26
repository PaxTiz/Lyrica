import AppKit

/// Simulated playback (`--demo`), to try the display without Music or network access.
@MainActor
final class DemoPlayer: PlayerSource {
    var onChange: (() -> Void)?
    let embeddedLyrics: String? = DemoPlayer.lyricsfile
    private let started = Date.now
    private let track = Track(title: "Demo Song", artist: "MenuBar Lyrics", album: "", duration: 56)

    func prepare() async -> Bool { true }

    func reading() -> PlaybackReading? {
        let now = Date.now
        let position = now.timeIntervalSince(started).truncatingRemainder(dividingBy: track.duration)
        return PlaybackReading(isPlaying: true, position: position, date: now)
    }

    func currentTrack() -> Track? { track }

    private var favorite = false
    func isFavorite() -> Bool? { favorite }
    func setFavorite(_ isFavorite: Bool) { favorite = isFavorite }

    func playlists() -> [Playlist] { [Playlist(id: "1", name: "Demo Playlist"), Playlist(id: "2", name: "Another One")] }
    func add(to playlist: Playlist) -> Bool { true }
    func addToLibrary() {}

    func artwork() -> Data? {
        let image = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemPink, .systemOrange, .systemPurple])?.draw(in: rect, angle: 60)
            return true
        }
        return image.tiffRepresentation
    }

    private static let lines: [(start: Double, end: Double, text: String, hasWordTiming: Bool)] = [
        (2, 4.6, "This is a first line to begin with", true),
        (5, 7.4, "Then another one to keep the beat", true),
        (8, 11.8, "This one is a lot longer, to see how the menu bar splits it into several pieces", true),
        (12, 13, "Short", true),
        (19, 21.5, "After the break, the words are back", true),
        (22, 22.6, "One", true),
        (23, 23.6, "Two", true),
        (24, 24.6, "Three", true),
        (25, 25.6, "Four", true),
        (26, 31, "And now we slow right down", true),
        (32, 34, "Here the words come much faster than they did a moment ago", true),
        (35, 38, "This line has no word timing", false),
        (39, 42, "Neither does this one", false),
        (43, 46, "The demo is almost over", false),
        (47, 50, "And it starts again", false),
    ]

    private static var lyricsfile: String {
        var yaml = "version: '1.0'\nlines:\n"
        for line in lines {
            yaml += "- text: \"\(line.text)\"\n"
            yaml += "  start_ms: \(line.start.milliseconds)\n  end_ms: \(line.end.milliseconds)\n"
            guard line.hasWordTiming else { continue }
            yaml += "  words:\n"
            let words = line.text.split(separator: " ")
            let weights = words.indices.map { [1.0, 0.6, 1.5, 0.8][$0 % 4] }
            let unit = (line.end - line.start) / weights.reduce(0, +)
            var time = line.start
            for (index, word) in words.enumerated() {
                let space = index + 1 < words.count ? " " : ""
                yaml += "  - text: \"\(word)\(space)\"\n    start_ms: \(time.milliseconds)\n"
                time += unit * weights[index]
            }
        }
        return yaml
    }
}
