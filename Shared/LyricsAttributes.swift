import ActivityKit
import Foundation

/// Données échangées entre l'app et l'extension widget.
/// ActivityKit limite l'ensemble (attributs + état) à 4 Ko.
struct LyricsAttributes: ActivityAttributes {
    /// Bout de texte et moment où il est chanté.
    struct Segment: Codable, Hashable, Sendable {
        var text: String
        var start: Date
        var end: Date
    }

    /// Vers voisin de celui qui est chanté. `id` est son rang dans le morceau.
    struct Row: Codable, Hashable, Sendable, Identifiable {
        var id: Int
        var text: String
    }

    struct ContentState: Codable, Hashable, Sendable {
        var title: String
        var artist: String
        /// Miniature JPEG très compressée, transportée dans l'état pour éviter un App Group.
        var artwork: Data?
        /// Couleur dominante de la pochette, en 0xRRGGBB.
        var accent: UInt32?

        var previous: Row?
        var currentID: Int
        /// Vers en cours, découpé en lignes pour la vue étendue.
        var current: [Segment]
        var next: [Row]
        /// Barre des menus : un segment (zone droite) ou deux (à cheval sur les deux zones).
        var compact: [Segment]
        /// `false` quand il n'y a rien à chanter : le texte s'affiche alors sans remplissage.
        var isSynced: Bool
        /// Le texte se remplit jusqu'à `fillTo`, en `fillDuration` secondes.
        var fillTo: Date
        var fillDuration: TimeInterval

        var start: Date
        var end: Date
        /// Moment de la mise en pause, ou `nil` pendant la lecture.
        var pausedAt: Date?
    }
}

extension LyricsAttributes.ContentState {
    static let maxEncodedBytes = 3_600
    /// Affiché pendant les passages sans paroles.
    static let breakText = "● ● ●"

    var isPlaying: Bool { pausedAt == nil }

    /// Raccourcit les textes, puis retire la pochette si l'état dépasse encore la limite.
    func fittingSizeLimit() -> Self {
        var copy = self
        copy.title = String(title.prefix(80))
        copy.artist = String(artist.prefix(80))
        copy.previous?.text = String((previous?.text ?? "").prefix(80))
        copy.current = Array(current.prefix(3))
        copy.next = next.prefix(2).map { .init(id: $0.id, text: String($0.text.prefix(80))) }
        if copy.encodedSize > Self.maxEncodedBytes { copy.artwork = nil }
        return copy
    }

    private var encodedSize: Int {
        (try? JSONEncoder().encode(self).count) ?? .max
    }
}
