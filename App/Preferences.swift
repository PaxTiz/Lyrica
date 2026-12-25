import Foundation

enum DisplayMode: String, CaseIterable, Identifiable {
    case liveActivity, menuBar, both

    var id: Self { self }
    var showsActivity: Bool { self != .menuBar }
    var showsMenuBarText: Bool { self != .liveActivity }
    var label: String {
        switch self {
        case .liveActivity: "Live Activity"
        case .menuBar: "Text in the Menu Bar"
        case .both: "Both"
        }
    }
}

enum CompactWidth: String, CaseIterable, Identifiable {
    case narrow, wide

    var id: Self { self }
    var label: String { self == .narrow ? "Compact" : "Wide" }
    /// Number of characters that fit, measured on macOS 27.3.
    var maxLength: Int { self == .narrow ? 20 : 32 }
}

@MainActor
struct Preferences {
    private let defaults = UserDefaults.standard

    var displayMode: DisplayMode {
        get { defaults.string(forKey: "displayMode").flatMap(DisplayMode.init) ?? .liveActivity }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "displayMode") }
    }

    var compactWidth: CompactWidth {
        get { defaults.string(forKey: "compactWidth").flatMap(CompactWidth.init) ?? .narrow }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "compactWidth") }
    }

    var globalOffset: TimeInterval {
        get { defaults.double(forKey: "globalOffset") }
        nonmutating set { defaults.set(newValue, forKey: "globalOffset") }
    }

    func songOffset(for track: Track) -> TimeInterval {
        defaults.dictionary(forKey: "songOffsets")?[Self.key(for: track)] as? Double ?? 0
    }

    func setSongOffset(_ offset: TimeInterval, for track: Track) {
        var offsets = defaults.dictionary(forKey: "songOffsets") ?? [:]
        offsets[Self.key(for: track)] = offset == 0 ? nil : offset
        defaults.set(offsets, forKey: "songOffsets")
    }

    private static func key(for track: Track) -> String {
        "\(track.artist)|\(track.title)|\(Int(track.duration.rounded()))"
    }
}
