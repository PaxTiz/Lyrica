import Foundation

struct CatalogSong: Decodable, Equatable {
    var trackName: String?
    var artistName: String?
    var collectionName: String?
    var trackTimeMillis: Double?
    var artworkUrl100: URL?
}

enum ArtworkCatalog {
    static func artworkURL(for track: Track, country: String) async -> URL? {
        let term = "\(track.artist) \(track.title.simplifiedTitle)"
        var songs = await songs(at: "search", ["term": term, "entity": "song", "limit": "25", "country": country])
        if let match = bestMatch(for: track, in: songs), isSameAlbum(match, track) { return match.artworkUrl100 }

        // The search API misses part of the streaming catalog. The Apple Music website finds everything,
        // and the API can then look up the IDs found there.
        let ids = await webSongIDs(term: term, country: country)
        if !ids.isEmpty {
            songs += await Self.songs(at: "lookup", ["id": ids.joined(separator: ","), "country": country])
        }
        return bestMatch(for: track, in: songs)?.artworkUrl100
    }

    static func bestMatch(for track: Track, in songs: [CatalogSong]) -> CatalogSong? {
        let candidates = songs.filter { isSameSong($0, track) && $0.artworkUrl100 != nil }
        return candidates.first { isSameAlbum($0, track) } ?? candidates.first
    }

    static func songIDs(inPage html: String) -> [String] {
        var seen = Set<String>()
        return html.matches(of: /\/album\/[^"\s?]+\?i=(\d+)/).map { String($0.1) }.filter { seen.insert($0).inserted }
    }

    private static func isSameSong(_ song: CatalogSong, _ track: Track) -> Bool {
        let title = (song.trackName ?? "").simplifiedTitle.comparisonKey
        guard title == track.title.simplifiedTitle.comparisonKey else { return false }
        if track.duration > 0, let duration = song.trackTimeMillis, abs(duration / 1000 - track.duration) > 3 { return false }
        let (left, right) = ((song.artistName ?? "").comparisonKey, track.artist.comparisonKey)
        return !left.isEmpty && !right.isEmpty && (left.contains(right) || right.contains(left))
    }

    private static func isSameAlbum(_ song: CatalogSong, _ track: Track) -> Bool {
        (song.collectionName ?? "").comparisonKey == track.album.comparisonKey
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
        guard let (data, response) = try? await URLSession.shared.data(from: URL(string: address, query: query)),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
