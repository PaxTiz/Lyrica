import Foundation

/// Sent by the heart button to the app, which is the only one that can talk to Music.
/// A sandboxed extension can only attach a string to a distributed notification.
struct FavoriteRequest: Codable {
    static let notification = Notification.Name("local.menubarlyrics.favorite")

    /// Title on display, in case the song changes right before the click.
    var song: String
    var isFavorite: Bool

    func send() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        DistributedNotificationCenter.default().postNotificationName(
            Self.notification, object: String(decoding: data, as: UTF8.self), userInfo: nil, deliverImmediately: true
        )
    }

    init(song: String, isFavorite: Bool) {
        self.song = song
        self.isFavorite = isFavorite
    }

    init?(_ notification: Notification) {
        guard let text = notification.object as? String,
              let request = try? JSONDecoder().decode(Self.self, from: Data(text.utf8)) else { return nil }
        self = request
    }
}
