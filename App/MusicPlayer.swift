import AppKit

/// Lit l'état de l'app Musique : AppleScript pour la position, notification système pour les changements.
@MainActor
final class MusicPlayer: PlayerSource {
    nonisolated static let bundleID = "com.apple.Music"

    var onChange: (() -> Void)?
    let embeddedLyrics: String? = nil

    private var isAuthorized = false
    /// Secours pour les titres en streaming, qu'AppleScript ne décrit pas toujours.
    private var notifiedTrack: Track?
    private var observer: (any NSObjectProtocol)?

    private let stateScript = NSAppleScript(source: """
        with timeout of 3 seconds
            tell application id "com.apple.Music"
                set theState to "stopped"
                if player state is playing then set theState to "playing"
                if player state is paused then set theState to "paused"
                set thePosition to 0
                try
                    set thePosition to (player position) as real
                end try
                set theResult to {theState, thePosition}
                try
                    set theTrack to current track
                    set theResult to theResult & {name of theTrack, artist of theTrack, album of theTrack, duration of theTrack}
                end try
                return theResult
            end tell
        end timeout
        """)

    private let artworkScript = NSAppleScript(source: """
        with timeout of 3 seconds
            tell application id "com.apple.Music" to return raw data of artwork 1 of current track
        end timeout
        """)

    init() {
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            let title = info?["Name"] as? String
            let artist = info?["Artist"] as? String
            let album = info?["Album"] as? String
            let milliseconds = (info?["Total Time"] as? NSNumber)?.doubleValue
            MainActor.assumeIsolated {
                self?.notifiedTrack = title.map {
                    Track(title: $0, artist: artist ?? "", album: album ?? "", duration: (milliseconds ?? 0) / 1000)
                }
                self?.onChange?()
            }
        }
    }

    // AppleScript lancerait Musique si elle était fermée : toujours vérifier avant.
    private var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }

    func prepare() async -> Bool {
        guard isRunning, !isAuthorized else { return true }
        let status = await Task.detached { Self.requestAutomationPermission() }.value
        isAuthorized = status == noErr
        // Musique peut s'être fermée entre-temps : ce n'est pas un refus.
        return isAuthorized || status == OSStatus(procNotFound)
    }

    func snapshot() -> PlayerSnapshot? {
        guard isRunning, isAuthorized, let result = run(stateScript), result.numberOfItems >= 2 else { return nil }
        let state = result.atIndex(1)?.stringValue
        guard state == "playing" || state == "paused" else { return nil }

        var track = notifiedTrack
        if result.numberOfItems >= 6, let title = result.atIndex(3)?.stringValue, !title.isEmpty {
            track = Track(
                title: title,
                artist: result.atIndex(4)?.stringValue ?? "",
                album: result.atIndex(5)?.stringValue ?? "",
                duration: result.atIndex(6)?.doubleValue ?? 0
            )
        }
        guard let track else { return nil }
        return PlayerSnapshot(
            track: track,
            isPlaying: state == "playing",
            position: result.atIndex(2)?.doubleValue ?? 0,
            date: .now
        )
    }

    func artwork() -> Data? {
        guard isRunning, isAuthorized else { return nil }
        return run(artworkScript)?.data
    }

    private func run(_ script: NSAppleScript?) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = script?.executeAndReturnError(&error)
        if let error {
            log.debug("AppleScript : \(error, privacy: .public)")
            return nil
        }
        return result
    }

    /// Bloque jusqu'à la réponse à la demande d'autorisation : à appeler hors du fil principal.
    nonisolated private static func requestAutomationPermission() -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let descriptor = target.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, true)
    }
}
