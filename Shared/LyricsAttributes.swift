import ActivityKit
import Foundation

typealias LyricsState = LyricsAttributes.ContentState

/// Data sent by the app to the widget extension, limited to 4 KB by ActivityKit.
/// Times are in milliseconds from the start of the song.
struct LyricsAttributes: ActivityAttributes {
    struct Segment: Codable, Hashable, Identifiable {
        /// Also the time at which it starts.
        var id: Int
        var text: String
        var strips: [Strip]
    }

    /// `end` is where the strip stops, in thousandths of the text width. `start` is counted from its segment.
    struct Strip: Hashable {
        var end: Int
        var start: Int
        var duration: Int
    }

    struct Row: Codable, Hashable, Identifiable {
        var id: Int
        var text: String
    }

    /// Line of the expanded view.
    struct Block: Codable, Hashable, Identifiable {
        var id: Int
        var rows: [Segment]
    }

    /// Menu bar text: one segment, or two when it spans both compact regions.
    struct Chunk: Codable, Hashable, Identifiable {
        var id: Int
        var show: Int
        var segments: [Segment]
    }

    /// What starts before `until` is animated, with a delay counted from `from`.
    struct Window: Codable, Hashable {
        var from = 0
        var until = 0
    }

    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        /// Tiny JPEG, sent with the state because sharing files would require an App Group.
        var artwork: Data?
        /// Main color of the artwork, as 0xRRGGBB.
        var accent: UInt32?
        /// `nil` when Music does not say.
        var isFavorite: Bool?

        var previous: [Row] = []
        var current: Block
        /// Kept hidden until its turn, so that its fill can be animated.
        var upcoming: Block?
        var next: [Row] = []
        /// The visible chunk, then the next ones, which appear on their own at the right time.
        var compact: [Chunk]
        var window = Window(from: 0, until: 1)
        var isSynced = false

        var start: Date
        var end: Date
        var pausedAt: Date?
    }
}

/// Encoded as an array, because field names would use too much of the 4 KB.
extension LyricsAttributes.Strip: Codable {
    init(from decoder: any Decoder) throws {
        var values = try decoder.unkeyedContainer()
        end = try values.decode(Int.self)
        start = try values.decode(Int.self)
        duration = try values.decode(Int.self)
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.unkeyedContainer()
        try values.encode(end)
        try values.encode(start)
        try values.encode(duration)
    }
}

extension LyricsState {
    private static let maxEncodedBytes = 3_700
    private static let maxTextLength = 80

    var isPlaying: Bool { pausedAt == nil }

    func fittingSizeLimit() -> Self {
        func shortened(_ rows: [LyricsAttributes.Row]) -> [LyricsAttributes.Row] {
            rows.map { .init(id: $0.id, text: String($0.text.prefix(Self.maxTextLength))) }
        }
        var copy = self
        copy.title = String(title.prefix(Self.maxTextLength))
        copy.artist = String(artist.prefix(Self.maxTextLength))
        copy.previous = shortened(previous)
        copy.next = shortened(next)
        copy.current.rows = Array(current.rows.prefix(3))
        copy.upcoming?.rows = Array(upcoming?.rows.prefix(3) ?? [])
        while copy.encodedSize > Self.maxEncodedBytes, copy.next.count > 2 { copy.next.removeLast() }
        while copy.encodedSize > Self.maxEncodedBytes, copy.compact.count > 2 { copy.compact.removeLast() }
        if copy.encodedSize > Self.maxEncodedBytes { copy.upcoming = nil }
        if copy.encodedSize > Self.maxEncodedBytes { copy.artwork = nil }
        return copy
    }

    private var encodedSize: Int {
        (try? JSONEncoder().encode(self).count) ?? .max
    }
}
