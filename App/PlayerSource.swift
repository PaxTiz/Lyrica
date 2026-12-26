import Foundation

struct Playlist: Identifiable, Equatable {
    var id: String
    var name: String
}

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
    /// Only the playlists that songs can be added to.
    func playlists() -> [Playlist]
    /// Returns `false` if the current song is not in the library yet, which it must be first.
    func add(to playlist: Playlist) -> Bool
    func addToLibrary()
}
