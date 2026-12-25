import CryptoKit
import Foundation

enum LyricsResult: Codable, Equatable, Sendable {
    case synced(String)
    case instrumental
    case notFound
}

/// Récupère les paroles synchronisées sur LRCLIB et les garde en cache sur disque.
actor LyricsService {
    private struct Entry: Decodable {
        var trackName: String?
        var artistName: String?
        var duration: Double?
        var instrumental: Bool?
        var syncedLyrics: String?
    }

    private let session: URLSession
    private let cacheDirectory: URL

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpAdditionalHeaders = ["User-Agent": "MenuBarLyrics/1.0"]
        session = URLSession(configuration: configuration)
        cacheDirectory = URL.cachesDirectory.appending(path: "MenuBarLyrics/lyrics", directoryHint: .isDirectory)
    }

    func lyrics(for track: Track) async throws -> LyricsResult {
        let cacheFile = cacheDirectory.appending(path: cacheKey(track) + ".json")
        if let data = try? Data(contentsOf: cacheFile),
           let cached = try? JSONDecoder().decode(LyricsResult.self, from: data) {
            return cached
        }

        let result = try await fetch(track)
        // « Introuvable » n'est pas mis en cache : la base LRCLIB s'enrichit en continu.
        if result != .notFound, let data = try? JSONEncoder().encode(result) {
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            try? data.write(to: cacheFile, options: .atomic)
        }
        return result
    }

    private func fetch(_ track: Track) async throws -> LyricsResult {
        var exact = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "album_name", value: track.album),
        ]
        if track.duration > 0 {
            exact.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        }
        if let data = try await get("get", exact),
           let entry = try? JSONDecoder().decode(Entry.self, from: data),
           let result = Self.result(from: entry) {
            return result
        }

        let search = [
            URLQueryItem(name: "track_name", value: Self.simplified(track.title)),
            URLQueryItem(name: "artist_name", value: track.artist),
        ]
        guard let data = try await get("search", search) else { return .notFound }
        let candidates = try JSONDecoder().decode([Entry].self, from: data)
            .filter { entry in
                // Une autre version du morceau décalerait toutes les paroles.
                guard track.duration > 0, let duration = entry.duration else { return true }
                return abs(duration - track.duration) <= 3
            }
            .sorted { abs(($0.duration ?? 0) - track.duration) < abs(($1.duration ?? 0) - track.duration) }
        return candidates.lazy.compactMap(Self.result).first ?? .notFound
    }

    private func get(_ path: String, _ query: [URLQueryItem]) async throws -> Data? {
        var components = URLComponents(string: "https://lrclib.net/api/\(path)")!
        components.queryItems = query
        // URLComponents laisse « + » tel quel, et le serveur le lirait comme une espace.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
        let (data, response) = try await session.data(from: components.url!)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 404: return nil
        default: throw URLError(.badServerResponse)
        }
    }

    private static func result(from entry: Entry) -> LyricsResult? {
        if let synced = entry.syncedLyrics, !synced.isEmpty { return .synced(synced) }
        return entry.instrumental == true ? .instrumental : nil
    }

    /// « Titre (feat. X) » ou « Titre - Remastered 2011 » → « Titre »
    static func simplified(_ title: String) -> String {
        var result = title
        for pattern in [#"\s*[\(\[][^\)\]]*(feat|ft\.|with|remaster|version|edit)[^\)\]]*[\)\]]"#,
                        #"\s+-\s+.*(remaster|version|edit|mix).*$"#] {
            result = result.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return result.isEmpty ? title : result
    }

    private func cacheKey(_ track: Track) -> String {
        let id = "\(track.artist)|\(track.title)|\(track.album)|\(Int(track.duration.rounded()))"
        return SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
