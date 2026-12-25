import AppKit

@MainActor
protocol PlayerSource: AnyObject {
    /// Appelé dès que la lecture change (morceau, pause…).
    var onChange: (() -> Void)? { get set }
    /// Paroles fournies par la source elle-même ; sinon elles viennent de LRCLIB.
    var embeddedLyrics: String? { get }
    /// Demande l'autorisation si besoin. Renvoie `false` si elle est refusée.
    func prepare() async -> Bool
    /// Position de lecture, ou `nil` si rien n'est en cours. Appelé souvent : doit rester rapide.
    func reading() -> PlaybackReading?
    func currentTrack() -> Track?
    func artwork() -> Data?
}

/// Lecture simulée (`--demo`) pour tester l'affichage sans Musique ni réseau.
@MainActor
final class DemoPlayer: PlayerSource {
    var onChange: (() -> Void)?
    private let started = Date.now
    private let track = Track(title: "Morceau de démonstration", artist: "MenuBar Lyrics", album: "", duration: 56)

    /// Mots minutés irrégulièrement, comme dans une vraie chanson. Les derniers vers n'en ont pas.
    let embeddedLyrics: String? = {
        let lines: [(start: Double, end: Double, text: String, isTimed: Bool)] = [
            (2, 4.6, "Une première ligne pour commencer", true),
            (5, 7.4, "Puis une autre qui suit la mesure", true),
            (8, 11.8, "Celle-ci est nettement plus longue, pour voir comment la barre des menus la découpe", true),
            (12, 13, "Court", true),
            (19, 21.5, "Après la pause, le texte revient", true),
            (22, 22.6, "Un", true),
            (23, 23.6, "Deux", true),
            (24, 24.6, "Trois", true),
            (25, 25.6, "Quatre", true),
            (26, 31, "Et l'on ralentit doucement", true),
            (32, 34, "Ici les mots s'enchaînent beaucoup plus vite que tout à l'heure", true),
            (35, 38, "Ce vers n'a pas de mots minutés", false),
            (39, 42, "Celui-ci non plus", false),
            (43, 46, "Bientôt la fin de la démo", false),
            (47, 50, "Et on recommence", false),
        ]
        var yaml = "version: '1.0'\nlines:\n"
        func ms(_ time: Double) -> Int { Int((time * 1000).rounded()) }
        for line in lines {
            yaml += "- text: \"\(line.text)\"\n  start_ms: \(ms(line.start))\n  end_ms: \(ms(line.end))\n"
            guard line.isTimed else { continue }
            yaml += "  words:\n"
            let words = line.text.split(separator: " ")
            let weights = words.indices.map { [1.0, 0.6, 1.5, 0.8][$0 % 4] }
            var time = line.start
            for (index, word) in words.enumerated() {
                let space = index + 1 < words.count ? " " : ""
                yaml += "  - text: \"\(word)\(space)\"\n    start_ms: \(ms(time))\n"
                time += (line.end - line.start) * weights[index] / weights.reduce(0, +)
            }
        }
        return yaml
    }()

    func prepare() async -> Bool { true }

    func artwork() -> Data? {
        let image = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemPink, .systemOrange, .systemPurple])?.draw(in: rect, angle: 60)
            return true
        }
        return image.tiffRepresentation
    }

    func currentTrack() -> Track? { track }

    func reading() -> PlaybackReading? {
        let now = Date.now
        let position = now.timeIntervalSince(started).truncatingRemainder(dividingBy: track.duration)
        return PlaybackReading(isPlaying: true, position: position, date: now)
    }
}
