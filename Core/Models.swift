import Foundation

struct Track: Equatable, Sendable {
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval

    /// L'album est exclu : il peut différer entre AppleScript et la notification système.
    func isSameSong(as other: Track?) -> Bool {
        guard let other else { return false }
        return title == other.title && artist == other.artist && abs(duration - other.duration) < 2
    }
}

/// Position de lecture relevée à un instant précis.
struct PlaybackReading: Equatable, Sendable {
    var isPlaying: Bool
    var position: TimeInterval
    var date: Date
}

/// Position en continu, déduite de relevés espacés. La médiane des derniers relevés écarte
/// ceux que l'app Musique a mis du temps à renvoyer.
struct PlaybackClock: Sendable {
    private static let sampleCount = 5
    /// Au-delà, ce n'est plus une imprécision mais un déplacement dans le morceau.
    private static let jumpThreshold: TimeInterval = 0.35

    private(set) var isPlaying = false
    private var starts: [Date] = []
    private var pausedPosition: TimeInterval = 0

    /// `false` tant qu'il manque des relevés pour une position fiable.
    var isSettled: Bool { !isPlaying || starts.count >= Self.sampleCount }

    /// Renvoie `true` si la lecture a sauté : déplacement, reprise ou changement de morceau.
    mutating func update(_ reading: PlaybackReading) -> Bool {
        let expected = position(at: reading.date)
        let jumped = isPlaying != reading.isPlaying || abs(reading.position - expected) > Self.jumpThreshold
        isPlaying = reading.isPlaying
        pausedPosition = reading.position
        if jumped { starts = [] }
        starts = (starts + [reading.date - reading.position]).suffix(Self.sampleCount)
        return jumped
    }

    func position(at date: Date) -> TimeInterval {
        guard isPlaying, !starts.isEmpty else { return pausedPosition }
        return max(0, date.timeIntervalSince(starts.sorted()[starts.count / 2]))
    }
}
