import AppKit

@MainActor
protocol PlayerSource: AnyObject {
    /// Appelé dès que la lecture change (morceau, pause…).
    var onChange: (() -> Void)? { get set }
    /// Paroles LRC fournies par la source elle-même ; sinon elles viennent de LRCLIB.
    var embeddedLyrics: String? { get }
    /// Demande l'autorisation si besoin. Renvoie `false` si elle est refusée.
    func prepare() async -> Bool
    func snapshot() -> PlayerSnapshot?
    func artwork() -> Data?
}

/// Lecture simulée (`--demo`) pour tester l'affichage sans Musique ni réseau.
@MainActor
final class DemoPlayer: PlayerSource {
    var onChange: (() -> Void)?
    private let started = Date.now
    private let track = Track(title: "Morceau de démonstration", artist: "MenuBar Lyrics", album: "", duration: 64)

    let embeddedLyrics: String? = """
        [00:02.00]Une première ligne pour commencer
        [00:05.00]Puis une autre qui suit la mesure
        [00:08.00]Celle-ci est nettement plus longue, pour voir où la barre des menus décide de couper
        [00:12.00]Court
        [00:14.00]
        [00:17.00]Après la pause, le texte revient
        [00:20.00]Un
        [00:21.00]Deux
        [00:22.00]Trois
        [00:23.00]Quatre
        [00:24.00]Et l'on ralentit doucement
        [00:30.00]La démo boucle toutes les minutes
        [00:45.00]Bientôt la fin
        [00:55.00]Et on recommence
        """

    func prepare() async -> Bool { true }

    func artwork() -> Data? {
        let image = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemPink, .systemOrange, .systemPurple])?.draw(in: rect, angle: 60)
            return true
        }
        return image.tiffRepresentation
    }

    func snapshot() -> PlayerSnapshot? {
        let now = Date.now
        let position = now.timeIntervalSince(started).truncatingRemainder(dividingBy: track.duration)
        return PlayerSnapshot(track: track, isPlaying: true, position: position, date: now)
    }
}
