import ActivityKit
import Foundation

/// Données échangées entre l'app et l'extension widget.
/// ActivityKit limite l'ensemble (attributs + état) à 4 Ko.
/// Les horaires sont en millisecondes depuis le début du morceau.
struct LyricsAttributes: ActivityAttributes {
    /// Texte rempli par bandes successives, une par mot ou syllabe.
    struct Segment: Codable, Hashable, Sendable, Identifiable {
        /// Horaire d'apparition : unique et stable d'une mise à jour à l'autre.
        var id: Int
        var text: String
        /// `[position de fin en millièmes de la largeur, début, durée]`
        var strips: [[Int]]
    }

    /// Vers voisin de celui qui est chanté. `id` est son rang dans le morceau.
    struct Row: Codable, Hashable, Sendable, Identifiable {
        var id: Int
        var text: String
    }

    /// Les bandes qui commencent avant `until` sont animées, avec un délai compté depuis `from`.
    struct Window: Codable, Hashable, Sendable {
        var from: Int
        var until: Int
    }

    struct ContentState: Codable, Hashable, Sendable {
        var title: String
        var artist: String
        /// Miniature JPEG très compressée, transportée dans l'état pour éviter un App Group.
        var artwork: Data?
        /// Couleur dominante de la pochette, en 0xRRGGBB.
        var accent: UInt32?

        var previous: [Row]
        var currentID: Int
        /// Vers en cours, découpé en lignes pour la vue étendue.
        var current: [Segment]
        var currentWindow: Window
        var next: [Row]
        /// Barre des menus : un segment (zone droite) ou deux (à cheval sur les deux zones).
        var compact: [Segment]
        var compactWindow: Window
        /// `false` quand il n'y a rien à chanter : le texte s'affiche alors sans remplissage.
        var isSynced: Bool

        var start: Date
        var end: Date
        /// Moment de la mise en pause, ou `nil` pendant la lecture.
        var pausedAt: Date?
    }
}

extension LyricsAttributes.ContentState {
    static let maxEncodedBytes = 3_700

    var isPlaying: Bool { pausedAt == nil }

    /// Raccourcit les textes, puis retire les vers les plus lointains, et en dernier recours la pochette.
    func fittingSizeLimit() -> Self {
        func shortened(_ rows: [LyricsAttributes.Row]) -> [LyricsAttributes.Row] {
            rows.map { .init(id: $0.id, text: String($0.text.prefix(80))) }
        }
        var copy = self
        copy.title = String(title.prefix(80))
        copy.artist = String(artist.prefix(80))
        copy.previous = shortened(previous)
        copy.next = shortened(next)
        copy.current = Array(current.prefix(3))
        while copy.encodedSize > Self.maxEncodedBytes, copy.next.count > 2 { copy.next.removeLast() }
        if copy.encodedSize > Self.maxEncodedBytes { copy.artwork = nil }
        return copy
    }

    private var encodedSize: Int {
        (try? JSONEncoder().encode(self).count) ?? .max
    }
}
