import Foundation

@MainActor
protocol PlayerSource: AnyObject {
    var onChange: (() -> Void)? { get set }
    var embeddedLyrics: String? { get }
    /// Asks for permission if needed. Returns `false` if it is denied.
    func prepare() async -> Bool
    /// Returns `nil` when nothing is playing. Called often, so it must be fast.
    func reading() -> PlaybackReading?
    func currentTrack() -> Track?
    func artwork() -> Data?
    /// Returns `nil` if the player does not know.
    func isFavorite() -> Bool?
    func setFavorite(_ isFavorite: Bool)
}
