import AppKit

@MainActor
final class MusicPlayer: PlayerSource {
    nonisolated static let bundleID = "com.apple.Music"

    var onChange: (() -> Void)?
    let embeddedLyrics: String? = nil

    private var isAuthorized = false
    /// Fallback for streamed songs, which AppleScript cannot always describe.
    private var notifiedTrack: Track?
    private var observer: (any NSObjectProtocol)?

    /// Kept separate from the song details: it answers in about 20 ms, instead of more than 100.
    private let readingScript = NSAppleScript(source: """
        with timeout of 3 seconds
            tell application id "com.apple.Music"
                set thePosition to player position
                if player state is playing then return {"playing", thePosition}
                if player state is paused then return {"paused", thePosition}
                return {"stopped", 0}
            end tell
        end timeout
        """)

    private let trackScript = NSAppleScript(source: """
        with timeout of 3 seconds
            tell application id "com.apple.Music" to tell current track to return {name, artist, album, duration}
        end timeout
        """)

    private let artworkScript = NSAppleScript(source: """
        with timeout of 3 seconds
            tell application id "com.apple.Music" to return raw data of artwork 1 of current track
        end timeout
        """)

    private let favoriteScript = MusicPlayer.favoriteScript("return favorited of item 1 of theVersions")

    /// A streamed song and its copy in the library are two different tracks. Once the copy exists, Music only
    /// takes that one into account for the favorites.
    private static func favoriteScript(_ action: String) -> NSAppleScript? {
        NSAppleScript(source: """
            with timeout of 3 seconds
                tell application id "com.apple.Music"
                    set theTrack to current track
                    set theName to name of theTrack
                    set theArtist to artist of theTrack
                    set theAlbum to album of theTrack
                    set theVersions to (every track of library playlist 1 ¬
                        whose name is theName and artist is theArtist and album is theAlbum)
                    if theVersions is {} then set theVersions to {theTrack}
                    \(action)
                end tell
            end timeout
            """)
    }

    init() {
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            let track = (info?["Name"] as? String).map {
                Track(
                    title: $0,
                    artist: info?["Artist"] as? String ?? "",
                    album: info?["Album"] as? String ?? "",
                    duration: ((info?["Total Time"] as? NSNumber)?.doubleValue ?? 0) / 1000
                )
            }
            MainActor.assumeIsolated {
                self?.notifiedTrack = track
                self?.onChange?()
            }
        }
    }

    func prepare() async -> Bool {
        guard isRunning, !isAuthorized else { return true }
        let status = await Task.detached { Self.requestAutomationPermission() }.value
        isAuthorized = status == noErr
        // Music may have quit in the meantime, which is not a denial.
        return isAuthorized || status == OSStatus(procNotFound)
    }

    func reading() -> PlaybackReading? {
        let before = Date.now
        guard let result = run(readingScript), result.numberOfItems == 2,
              let state = result.atIndex(1)?.stringValue, state != "stopped",
              let position = result.atIndex(2)?.doubleValue else { return nil }
        // The script exchanges two messages with Music, and the position is read during the first one.
        let elapsed = Date.now.timeIntervalSince(before)
        return PlaybackReading(isPlaying: state == "playing", position: position, date: before + elapsed / 4)
    }

    func currentTrack() -> Track? {
        guard canRunScripts else { return nil }
        guard let result = run(trackScript), result.numberOfItems == 4,
              let title = result.atIndex(1)?.stringValue, !title.isEmpty else { return notifiedTrack }
        return Track(
            title: title,
            artist: result.atIndex(2)?.stringValue ?? "",
            album: result.atIndex(3)?.stringValue ?? "",
            duration: result.atIndex(4)?.doubleValue ?? 0
        )
    }

    func artwork() -> Data? {
        run(artworkScript)?.data
    }

    func isFavorite() -> Bool? {
        run(favoriteScript)?.booleanValue
    }

    func setFavorite(_ isFavorite: Bool) {
        _ = run(Self.favoriteScript("""
            repeat with theVersion in theVersions
                set favorited of theVersion to \(isFavorite)
            end repeat
            """))
    }

    private var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }

    /// AppleScript would launch Music if it were closed.
    private var canRunScripts: Bool { isAuthorized && isRunning }

    private func run(_ script: NSAppleScript?) -> NSAppleEventDescriptor? {
        guard canRunScripts else { return nil }
        var error: NSDictionary?
        let result = script?.executeAndReturnError(&error)
        if let error {
            log.debug("AppleScript: \(error, privacy: .public)")
            return nil
        }
        return result
    }

    /// Blocks until the user answers, so it must not be called on the main thread.
    nonisolated private static func requestAutomationPermission() -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let descriptor = target.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, true)
    }
}
