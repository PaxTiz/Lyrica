import Foundation

struct Track: Equatable {
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval

    /// Ignores the album: AppleScript and the system notification may disagree on it.
    func isSameSong(as other: Track?) -> Bool {
        guard let other else { return false }
        return title == other.title && artist == other.artist && abs(duration - other.duration) < 2
    }
}
