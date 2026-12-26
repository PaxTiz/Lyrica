import AppIntents
import os
import SwiftUI

/// Runs in the extension. A `LiveActivityIntent` would run in the app, but macOS 27.3 never delivers it to an app
/// signed without a developer account. A link would work too, but it closes the expanded view.
struct FavoriteIntent: AppIntent {
    static let title: LocalizedStringResource = "Change Favorite"
    static let isDiscoverable = false

    @Parameter(title: "Song") var song: String
    @Parameter(title: "Favorite") var isFavorite: Bool

    init() {}

    init(song: String, isFavorite: Bool) {
        self.song = song
        self.isFavorite = isFavorite
    }

    func perform() async throws -> some IntentResult {
        Logger(subsystem: "local.menubarlyrics", category: "widget").info("Favorite clicked: \(isFavorite)")
        FavoriteRequest(song: song, isFavorite: isFavorite).send()
        return .result()
    }
}

struct FavoriteButton: View {
    let state: LyricsState

    var body: some View {
        if let isFavorite = state.isFavorite {
            Button(intent: FavoriteIntent(song: state.title, isFavorite: !isFavorite)) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isFavorite ? state.accentColor : .white.opacity(0.6))
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavorite ? "Remove from Favorites" : "Add to Favorites")
        }
    }
}
