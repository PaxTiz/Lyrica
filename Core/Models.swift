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

struct PlayerSnapshot: Equatable, Sendable {
    var track: Track
    var isPlaying: Bool
    var position: TimeInterval
    var date: Date

    func position(at now: Date) -> TimeInterval {
        let raw = isPlaying ? position + now.timeIntervalSince(date) : position
        return track.duration > 0 ? min(max(raw, 0), track.duration) : max(raw, 0)
    }
}
