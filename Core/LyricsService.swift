import CryptoKit
import Foundation

enum LyricsResult: Codable, Equatable {
    /// Lyricsfile or LRC source.
    case synced(String)
    case instrumental
    case notFound
}

actor LyricsService {
    /// Lyrics without word timing are looked up again from time to time, as LRCLIB keeps growing.
    private static let refreshInterval: TimeInterval = 7 * 86_400

    private let session: URLSession
    private let cacheDirectory = URL.cachesDirectory.appending(path: "MenuBarLyrics/lyrics-v2", directoryHint: .isDirectory)

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpAdditionalHeaders = ["User-Agent": "MenuBarLyrics/1.0"]
        session = URLSession(configuration: configuration)
    }

    func lyrics(for track: Track, ignoringCache: Bool = false) async throws -> LyricsResult {
        let file = cacheFile(for: track)
        let cached = ignoringCache ? nil : readCache(file)
        if let cached, !cached.isStale { return cached.result }

        do {
            let result = try await fetch(track)
            // A missing song is not cached: its lyrics can be added at any time.
            if result != .notFound { writeCache(result, to: file) }
            return result
        } catch {
            if let cached { return cached.result }
            throw error
        }
    }

    // MARK: Cache

    private func cacheFile(for track: Track) -> URL {
        let id = "\(track.artist)|\(track.title)|\(track.album)|\(Int(track.duration.rounded()))"
        let hash = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appending(path: hash + ".json")
    }

    private func readCache(_ file: URL) -> (result: LyricsResult, isStale: Bool)? {
        guard let data = try? Data(contentsOf: file),
              let result = try? JSONDecoder().decode(LyricsResult.self, from: data) else { return nil }
        if case .synced(let source) = result, LyricLine.parse(source).contains(where: { !$0.words.isEmpty }) {
            return (result, false)
        }
        let saved = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return (result, Date.now.timeIntervalSince(saved ?? .distantPast) > Self.refreshInterval)
    }

    private func writeCache(_ result: LyricsResult, to file: URL) {
        guard let data = try? JSONEncoder().encode(result) else { return }
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    // MARK: Network

    private func fetch(_ track: Track) async throws -> LyricsResult {
        var query = ["track_name": track.title, "artist_name": track.artist, "album_name": track.album]
        if track.duration > 0 { query["duration"] = String(Int(track.duration.rounded())) }
        let exact = try await get("get", query).flatMap { try? JSONDecoder().decode(LyricsEntry.self, from: $0) }
        var entries = [exact].compactMap(\.self)

        // The other versions help tell which timing to trust, but the exact entry is enough.
        do {
            let search = ["track_name": track.title.simplifiedTitle, "artist_name": track.artist]
            if let data = try await get("search", search) {
                entries += try JSONDecoder().decode([LyricsEntry].self, from: data)
            }
        } catch where !entries.isEmpty {}

        if let source = LyricsEntry.best(of: entries, for: track)?.source { return .synced(source) }
        return entries.first?.instrumental == true ? .instrumental : .notFound
    }

    private func get(_ path: String, _ query: [String: String]) async throws -> Data? {
        let (data, response) = try await session.data(from: URL(string: "https://lrclib.net/api/\(path)", query: query))
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 404: return nil
        default: throw URLError(.badServerResponse)
        }
    }
}
