import Foundation

/// Titre du catalogue Apple, tel que renvoyé par l'API iTunes.
struct CatalogSong: Decodable, Equatable, Sendable {
    var trackName: String?
    var artistName: String?
    var collectionName: String?
    var trackTimeMillis: Double?
    var artworkUrl100: URL?
}

/// Trouve la pochette d'un titre en streaming : Musique n'en fournit pas pour ceux-là.
enum ArtworkCatalog {
    static func artworkURL(for track: Track, country: String) async -> URL? {
        let term = "\(track.artist) \(LyricsService.simplified(track.title))"
        var songs = await songs(at: "search", ["term": term, "entity": "song", "limit": "25", "country": country])
        if let match = bestMatch(for: track, in: songs), isSameAlbum(match, track) { return match.artworkUrl100 }

        // L'API de recherche ignore une partie du catalogue en streaming. La recherche du site
        // Apple Music est complète : on y prend les identifiants, que l'API sait ensuite décrire.
        let ids = await webSongIDs(term: term, country: country)
        if !ids.isEmpty {
            songs += await Self.songs(at: "lookup", ["id": ids.joined(separator: ","), "country": country])
        }
        return bestMatch(for: track, in: songs)?.artworkUrl100
    }

    /// Le même enregistrement, de préférence sur le même album. `nil` plutôt qu'un autre morceau.
    static func bestMatch(for track: Track, in songs: [CatalogSong]) -> CatalogSong? {
        let candidates = songs.filter { isSameSong($0, track) && $0.artworkUrl100 != nil }
        return candidates.first { isSameAlbum($0, track) } ?? candidates.first
    }

    static func songIDs(inPage html: String) -> [String] {
        var seen = Set<String>()
        return html.matches(of: /\/album\/[^"\s?]+\?i=(\d+)/).map { String($0.1) }.filter { seen.insert($0).inserted }
    }

    private static func isSameSong(_ song: CatalogSong, _ track: Track) -> Bool {
        let title = normalized(LyricsService.simplified(song.trackName ?? ""))
        guard title == normalized(LyricsService.simplified(track.title)) else { return false }
        if track.duration > 0, let duration = song.trackTimeMillis, abs(duration / 1000 - track.duration) > 3 { return false }
        let (left, right) = (normalized(song.artistName ?? ""), normalized(track.artist))
        return !left.isEmpty && !right.isEmpty && (left.contains(right) || right.contains(left))
    }

    private static func isSameAlbum(_ song: CatalogSong, _ track: Track) -> Bool {
        normalized(song.collectionName ?? "") == normalized(track.album)
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    private static func songs(at endpoint: String, _ query: [String: String]) async -> [CatalogSong] {
        struct Response: Decodable { var results: [CatalogSong] }
        guard let data = await fetch("https://itunes.apple.com/\(endpoint)", query) else { return [] }
        return (try? JSONDecoder().decode(Response.self, from: data).results) ?? []
    }

    private static func webSongIDs(term: String, country: String) async -> [String] {
        guard let data = await fetch("https://music.apple.com/\(country.lowercased())/search", ["term": term]) else { return [] }
        return Array(songIDs(inPage: String(decoding: data, as: UTF8.self)).prefix(50))
    }

    private static func fetch(_ address: String, _ query: [String: String]) async -> Data? {
        var components = URLComponents(string: address)!
        components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
        guard let (data, response) = try? await URLSession.shared.data(from: components.url!),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
