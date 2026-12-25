import CryptoKit
import Foundation

enum LyricsResult: Codable, Equatable, Sendable {
    /// Source au format Lyricsfile ou LRC.
    case synced(String)
    case instrumental
    case notFound
}

/// Fiche LRCLIB.
struct LyricsEntry: Decodable, Sendable {
    var trackName: String?
    var duration: Double?
    var instrumental: Bool?
    var hasWordSync: Bool?
    var lyricsfile: String?
    var syncedLyrics: String?

    var source: String? {
        [lyricsfile, syncedLyrics].compactMap(\.self).first { source in
            LyricLine.parse(source).contains { !$0.text.isEmpty && $0.time > 0 }
        }
    }
}

/// Récupère les paroles synchronisées sur LRCLIB et les garde en cache sur disque.
actor LyricsService {
    /// Une fiche sans mots minutés est revérifiée de temps en temps : LRCLIB s'enrichit.
    private static let refreshInterval: TimeInterval = 7 * 86_400

    private let session: URLSession
    private let cacheDirectory: URL

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpAdditionalHeaders = ["User-Agent": "MenuBarLyrics/1.0"]
        session = URLSession(configuration: configuration)
        let root = URL.cachesDirectory.appending(path: "MenuBarLyrics", directoryHint: .isDirectory)
        cacheDirectory = root.appending(path: "lyrics-v2", directoryHint: .isDirectory)
        // Ancien cache, sans les mots minutés.
        try? FileManager.default.removeItem(at: root.appending(path: "lyrics"))
    }

    func lyrics(for track: Track, ignoringCache: Bool = false) async throws -> LyricsResult {
        let cacheFile = cacheDirectory.appending(path: cacheKey(track) + ".json")
        let cached = ignoringCache ? nil : readCache(cacheFile)
        if let cached, !cached.isStale { return cached.result }

        let result: LyricsResult
        do {
            result = try await fetch(track)
        } catch {
            // Hors ligne, mieux vaut des paroles un peu anciennes que rien.
            if let cached { return cached.result }
            throw error
        }
        // « Introuvable » n'est pas mis en cache : les paroles peuvent être ajoutées à tout moment.
        if result != .notFound, let data = try? JSONEncoder().encode(result) {
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            try? data.write(to: cacheFile, options: .atomic)
        }
        return result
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

    private func fetch(_ track: Track) async throws -> LyricsResult {
        var exact = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "album_name", value: track.album),
        ]
        if track.duration > 0 {
            exact.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        }
        var entries: [LyricsEntry] = []
        if let data = try await get("get", exact), let entry = try? JSONDecoder().decode(LyricsEntry.self, from: data) {
            entries.append(entry)
        }
        // Les autres versions servent à repérer celle dont le minutage est le plus sûr.
        let search = [
            URLQueryItem(name: "track_name", value: Self.simplified(track.title)),
            URLQueryItem(name: "artist_name", value: track.artist),
        ]
        do {
            if let data = try await get("search", search) {
                entries += try JSONDecoder().decode([LyricsEntry].self, from: data)
            }
        } catch where !entries.isEmpty {
            // La fiche exacte suffit.
        }
        if let best = Self.best(of: entries, for: track), let source = best.source { return .synced(source) }
        return entries.first?.instrumental == true ? .instrumental : .notFound
    }

    /// Fiche dont les horaires concordent le mieux avec les autres, en préférant les mots minutés.
    static func best(of entries: [LyricsEntry], for track: Track) -> LyricsEntry? {
        let title = normalized(simplified(track.title))
        let candidates = entries.compactMap { entry -> (entry: LyricsEntry, times: [String: [TimeInterval]])? in
            // Une autre version du morceau décalerait toutes les paroles.
            if track.duration > 0, let duration = entry.duration, abs(duration - track.duration) > 2.5 { return nil }
            if let name = entry.trackName, !normalized(name).contains(title), !title.contains(normalized(simplified(name))) {
                return nil
            }
            guard let source = entry.source else { return nil }
            let lines = LyricLine.parse(source).filter { !$0.text.isEmpty }
            return (entry, Dictionary(grouping: lines) { normalized($0.text) }.mapValues { $0.map(\.time) })
        }

        func agreement(_ index: Int) -> Double {
            let own = candidates[index].times
            let count = own.values.reduce(0) { $0 + $1.count }
            let others = candidates.indices.filter { $0 != index }
            guard count > 0, !others.isEmpty else { return 0 }
            return others.reduce(0) { sum, other in
                let matches = own.reduce(0) { matches, line in
                    let times = candidates[other].times[line.key] ?? []
                    return matches + line.value.filter { time in times.contains { abs($0 - time) <= 0.25 } }.count
                }
                return sum + Double(matches) / Double(count)
            } / Double(others.count)
        }

        let scores = candidates.indices.map { index in
            let entry = candidates[index].entry
            let distance = track.duration > 0 ? abs((entry.duration ?? track.duration) - track.duration) : 0
            return agreement(index) + (entry.hasWordSync == true ? 0.5 : 0) - distance * 0.05
        }
        return candidates.indices.max { scores[$0] < scores[$1] }.map { candidates[$0].entry }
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

    /// Lettres et chiffres seulement, sans casse ni accents, pour comparer des textes.
    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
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
