import Foundation
import Observation
import os

let log = Logger(subsystem: "local.menubarlyrics", category: "app")

@MainActor @Observable
final class LyricsEngine {
    enum Status: Equatable {
        case idle, loading, synced(wordByWord: Bool), instrumental, notFound, failed

        var isSynced: Bool { if case .synced = self { true } else { false } }
        var label: String {
            switch self {
            case .idle: "Nothing playing"
            case .loading: "Looking for lyrics…"
            case .synced(wordByWord: true): "Lyrics synced word by word"
            case .synced(wordByWord: false): "Lyrics synced line by line"
            case .instrumental: "Instrumental track"
            case .notFound: "No synced lyrics found"
            case .failed: "LRCLIB is unreachable"
            }
        }
    }

    /// Time for an update to show up on screen, measured on macOS 27.3.
    private static let displayLatency: TimeInterval = 0.2
    private static let reactionTime: TimeInterval = 0.15
    private static let pollInterval: TimeInterval = 2
    private static let fastPollInterval: TimeInterval = 0.4
    /// Safety net, as song changes normally come with a notification.
    private static let trackCheckInterval: TimeInterval = 10
    private static let pauseTimeout: TimeInterval = 120
    /// Adding a favorite takes Music about 3 s, during which it silently loses any other change.
    private static let favoriteDelay: TimeInterval = 4
    private static let favoriteAttempts = 3
    /// In seconds. Adding a streamed song to the library takes Music about 3 s.
    private static let libraryTimeout = 10
    private static let rowLength = 30
    private static let maxMenuBarLength = 60

    private(set) var track: Track?
    private(set) var status = Status.idle
    private(set) var isPlaying = false {
        didSet { if isPlaying != oldValue { updateAppNap() } }
    }
    private(set) var needsAutomationPermission = false
    private(set) var currentLine: String?
    /// `nil` when nothing is playing, or when Music does not say.
    private(set) var isFavorite: Bool?
    private(set) var playlists: [Playlist] = []
    /// Playlists the current song was just added to.
    private(set) var addedPlaylists: Set<Playlist.ID> = []
    private(set) var playlistProblem: String?
    /// In seconds. Positive offsets show the lyrics earlier.
    private(set) var songOffset: TimeInterval = 0
    var globalOffset: TimeInterval {
        didSet {
            preferences.globalOffset = globalOffset
            render()
        }
    }
    var displayMode: DisplayMode {
        didSet {
            preferences.displayMode = displayMode
            activity.allowRestart()
            render()
        }
    }
    var compactWidth: CompactWidth {
        didSet {
            preferences.compactWidth = compactWidth
            rebuildTimeline()
            render()
        }
    }

    @ObservationIgnored private let player: any PlayerSource
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let service = LyricsService()
    @ObservationIgnored private let activity = LiveActivityController()
    @ObservationIgnored private var clock = PlaybackClock()
    @ObservationIgnored private var lines: [LyricLine] = []
    @ObservationIgnored private var timeline = Timeline()
    @ObservationIgnored private var artwork: Artwork?
    @ObservationIgnored private var songStart = Date.distantPast
    @ObservationIgnored private var pausedSince: Date?
    @ObservationIgnored private var nextTrackCheck = Date.distantPast
    @ObservationIgnored private var napAssertion: (any NSObjectProtocol)?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var favoriteTask: Task<Void, Never>?
    @ObservationIgnored private var favoriteObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?

    init(player: any PlayerSource) {
        let preferences = Preferences()
        self.player = player
        self.preferences = preferences
        displayMode = preferences.displayMode
        compactWidth = preferences.compactWidth
        globalOffset = preferences.globalOffset
    }

    var activityProblem: String? { activity.problem }

    var menuBarText: String? {
        guard isPlaying, status.isSynced, let currentLine else { return nil }
        return currentLine.count > Self.maxMenuBarLength
            ? currentLine.prefix(Self.maxMenuBarLength - 1) + "…"
            : currentLine
    }

    // MARK: Life cycle

    func start() {
        favoriteObserver = DistributedNotificationCenter.default().addObserver(
            forName: FavoriteRequest.notification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let request = FavoriteRequest(notification) else { return }
            MainActor.assumeIsolated { self?.setFavorite(request.isFavorite, forSong: request.song) }
        }
        player.onChange = { [weak self] in
            self?.nextTrackCheck = .distantPast
            self?.refresh()
        }
        loop = Task { [weak self] in
            await self?.activity.endLeftovers()
            while !Task.isCancelled {
                guard let self else { return }
                needsAutomationPermission = await !player.prepare()
                refresh()
                await renderUntilNextPoll()
            }
        }
    }

    func stop() async {
        loop?.cancel()
        lyricsTask?.cancel()
        artworkTask?.cancel()
        await activity.endNow()
    }

    private func renderUntilNextPoll() async {
        let nextPoll = Date.now + (clock.isSettled ? Self.pollInterval : Self.fastPollInterval)
        while !Task.isCancelled, Date.now < nextPoll {
            let wait = min(nextPoll.timeIntervalSinceNow, timeToNextEvent() ?? .infinity)
            try? await Task.sleep(for: .seconds(max(wait, 0.02)), tolerance: .milliseconds(5))
            render()
        }
    }

    /// App Nap would slow down an app without windows, and delay the lyrics.
    private func updateAppNap() {
        if let napAssertion { ProcessInfo.processInfo.endActivity(napAssertion) }
        napAssertion = isPlaying
            ? ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Synced lyrics"
            )
            : nil
    }

    // MARK: Playback

    private func refresh() {
        guard let reading = player.reading() else { return clear() }
        let jumped = clock.update(reading)
        isPlaying = reading.isPlaying
        pausedSince = isPlaying ? nil : (pausedSince ?? .now)

        if jumped || track == nil || Date.now >= nextTrackCheck {
            nextTrackCheck = .now + Self.trackCheckInterval
            guard let current = player.currentTrack() else { return clear() }
            if !current.isSameSong(as: track) { change(to: current) }
            // Checked regularly, as it can also be changed in Music.
            if favoriteTask == nil { isFavorite = player.isFavorite() }
        }
        render()
    }

    private func change(to newTrack: Track) {
        track = newTrack
        favoriteTask?.cancel()
        favoriteTask = nil
        playlists = player.playlists()
        addedPlaylists = []
        playlistProblem = nil
        songOffset = preferences.songOffset(for: newTrack)
        activity.allowRestart()
        loadLyrics(for: newTrack)
        loadArtwork(for: newTrack)
    }

    private func clear() {
        lyricsTask?.cancel()
        artworkTask?.cancel()
        favoriteTask?.cancel()
        favoriteTask = nil
        clock = PlaybackClock()
        isPlaying = false
        pausedSince = nil
        track = nil
        isFavorite = nil
        playlists = []
        addedPlaylists = []
        playlistProblem = nil
        artwork = nil
        lines = []
        rebuildTimeline()
        status = .idle
        render()
    }

    // MARK: Favorite

    /// `song` is the title that was on display, possibly shortened.
    func setFavorite(_ newValue: Bool, forSong song: String) {
        guard track?.title.hasPrefix(song) == true, isFavorite != nil else { return }
        isFavorite = newValue
        render()
        // A click during a change is taken into account when that change is over.
        guard favoriteTask == nil else { return }
        favoriteTask = Task {
            for _ in 0..<Self.favoriteAttempts {
                guard let wanted = isFavorite, player.currentTrack()?.isSameSong(as: track) == true else { break }
                player.setFavorite(wanted)
                log.info("Favorite: \(wanted)")
                try? await Task.sleep(for: .seconds(Self.favoriteDelay))
                guard !Task.isCancelled else { return }
                if player.isFavorite() == isFavorite { break }
            }
            favoriteTask = nil
            isFavorite = player.isFavorite()
            render()
        }
    }

    // MARK: Playlists

    func add(to playlist: Playlist) {
        guard let song = track else { return }
        playlistProblem = nil
        Task {
            var isAdded = false
            for attempt in 0...Self.libraryTimeout {
                // The scripts work on the current song.
                guard player.currentTrack()?.isSameSong(as: song) == true else { break }
                isAdded = player.add(to: playlist)
                if isAdded { break }
                if attempt == 0 { player.addToLibrary() }
                try? await Task.sleep(for: .seconds(1))
            }
            log.info("Playlist: \(isAdded ? "added" : "failed", privacy: .public)")
            guard song.isSameSong(as: track) else { return }
            if isAdded {
                addedPlaylists.insert(playlist.id)
            } else {
                playlistProblem = "Could not add the song to \(playlist.name)"
            }
        }
    }

    // MARK: Lyrics and artwork

    func reloadLyrics() {
        guard let track else { return }
        loadLyrics(for: track, ignoringCache: true)
        render()
    }

    private func loadLyrics(for track: Track, ignoringCache: Bool = false) {
        lyricsTask?.cancel()
        lines = []
        rebuildTimeline()
        status = .loading
        lyricsTask = Task {
            do {
                let result = if let embedded = player.embeddedLyrics {
                    LyricsResult.synced(embedded)
                } else {
                    try await service.lyrics(for: track, ignoringCache: ignoringCache)
                }
                guard !Task.isCancelled else { return }
                show(result)
            } catch {
                guard !Task.isCancelled else { return }
                log.error("Lyrics: \(error.localizedDescription, privacy: .public)")
                status = .failed
            }
            render()
        }
    }

    private func show(_ result: LyricsResult) {
        switch result {
        case .synced(let source):
            lines = LyricLine.parse(source)
            rebuildTimeline()
            status = timeline.cues.isEmpty ? .notFound : .synced(wordByWord: lines.contains { !$0.words.isEmpty })
        case .instrumental:
            status = .instrumental
        case .notFound:
            status = .notFound
        }
    }

    private func rebuildTimeline() {
        timeline = Timeline(
            lines: lines,
            duration: track?.duration ?? 0,
            chunkLength: compactWidth.maxLength,
            rowLength: Self.rowLength
        )
    }

    private func loadArtwork(for track: Track) {
        artworkTask?.cancel()
        artwork = nil
        artworkTask = Task {
            let loaded = await Artwork.load(from: player.artwork(), track: track)
            guard !Task.isCancelled else { return }
            artwork = loaded
            render()
        }
    }

    // MARK: Sync settings

    func adjustSongOffset(by delta: TimeInterval) { setSongOffset(songOffset + delta) }

    func resetSongOffset() { setSongOffset(0) }

    func alignWithLineStartingNow() {
        let heard = clock.position(at: .now) - Self.reactionTime
        guard let start = timeline.nearestStart(to: heard + globalOffset + songOffset) else { return }
        setSongOffset(start - heard - globalOffset)
    }

    private func setSongOffset(_ offset: TimeInterval) {
        guard let track else { return }
        songOffset = (offset * 100).rounded() / 100
        preferences.setSongOffset(songOffset, for: track)
        render()
    }

    // MARK: Display

    private func lyricPosition(at now: Date) -> TimeInterval {
        let latency = isPlaying ? Self.displayLatency : 0
        return clock.position(at: now) + latency + globalOffset + songOffset
    }

    private func timeToNextEvent() -> TimeInterval? {
        guard isPlaying, status.isSynced else { return nil }
        let position = lyricPosition(at: .now)
        return timeline.nextEvent(after: position).map { $0 - position }
    }

    private func render() {
        guard let track else {
            currentLine = nil
            activity.show(nil)
            return
        }

        let now = Date.now
        let position = lyricPosition(at: now)
        let frame = status.isSynced ? timeline.frame(at: position) : nil
        let cue = status.isSynced ? timeline.cue(at: position) : nil
        let text = cue?.text ?? (status == .loading ? "…" : track.title)
        if currentLine != text { currentLine = text }

        let pausedTooLong = pausedSince.map { now.timeIntervalSince($0) > Self.pauseTimeout } ?? false
        guard displayMode.showsActivity, !pausedTooLong else {
            activity.show(nil)
            return
        }
        let builder = LyricsStateBuilder(
            track: track, artwork: artwork, isFavorite: isFavorite, width: compactWidth,
            start: stableStart(at: now), pausedAt: pausedSince
        )
        activity.show(frame.map { builder.state(for: $0, in: timeline, at: position) } ?? builder.state(message: text))
    }

    /// Ignores small variations, otherwise every reading would send an update.
    private func stableStart(at now: Date) -> Date {
        let reference = pausedSince ?? now
        let measured = reference - clock.position(at: reference)
        if abs(measured.timeIntervalSince(songStart)) > 0.3 { songStart = measured }
        return songStart
    }
}
