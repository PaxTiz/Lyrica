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

    /// La position est demandée en premier et seule avec l'état : la réponse arrive en 20 ms environ,
    /// contre plus de 100 avec les informations du morceau.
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

    func reading() -> PlaybackReading? {
        guard isRunning, isAuthorized else { return nil }
        let before = Date.now
        guard let result = run(readingScript), result.numberOfItems == 2,
              let state = result.atIndex(1)?.stringValue, state != "stopped",
              let position = result.atIndex(2)?.doubleValue else { return nil }
        // La position est relevée pendant le premier des deux échanges avec Musique.
        let elapsed = Date.now.timeIntervalSince(before)
        return PlaybackReading(isPlaying: state == "playing", position: position, date: before + elapsed / 4)
    }

    func currentTrack() -> Track? {
        guard isRunning, isAuthorized else { return nil }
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
