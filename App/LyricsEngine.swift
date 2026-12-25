import AppKit
import Observation
import os

let log = Logger(subsystem: "local.menubarlyrics", category: "app")

enum DisplayMode: String, CaseIterable, Identifiable {
    case liveActivity, menuBar, both

    var id: Self { self }
    var showsActivity: Bool { self != .menuBar }
    var showsMenuBarText: Bool { self != .liveActivity }
    var label: String {
        switch self {
        case .liveActivity: "Activité en direct"
        case .menuBar: "Texte dans la barre des menus"
        case .both: "Les deux"
        }
    }
}

/// Place occupée par l'activité dans la barre des menus.
enum CompactWidth: String, CaseIterable, Identifiable {
    case narrow, wide

    var id: Self { self }
    var label: String { self == .narrow ? "Compacte" : "Large" }
    /// Nombre de caractères qui tiennent sur une ligne (mesuré sur macOS 27.3).
    var maxLength: Int { self == .narrow ? 20 : 32 }
}

/// Suit la lecture, choisit la ligne à afficher et la transmet à l'activité en direct.
@MainActor @Observable
final class LyricsEngine {
    enum Status { case idle, loading, synced, instrumental, notFound, failed }

    /// Temps entre l'envoi d'une mise à jour et son affichage (mesuré sur macOS 27.3).
    private static let displayLatency: TimeInterval = 0.2
    /// Temps de réaction entre un vers entendu et le clic.
    private static let reactionTime: TimeInterval = 0.15
    private static let pollInterval: TimeInterval = 2
    private static let fastPollInterval: TimeInterval = 0.4
    /// Filet de sécurité : les changements de morceau sont normalement notifiés.
    private static let trackCheckInterval: TimeInterval = 10
    private static let pauseTimeout: TimeInterval = 120
    /// Longueur d'une ligne dans la vue étendue.
    private static let rowLength = 30
    private static let previousCount = 2
    private static let nextCount = 7

    private(set) var track: Track?
    private(set) var status = Status.idle
    private(set) var hasWordTiming = false
    private(set) var isPlaying = false {
        didSet { if isPlaying != oldValue { updateAppNap() } }
    }
    private(set) var needsAutomationPermission = false
    private(set) var currentLine: String?
    var activityProblem: String? { activity.problem }

    var displayMode: DisplayMode {
        didSet {
            UserDefaults.standard.set(displayMode.rawValue, forKey: "displayMode")
            activity.allowRestart()
            render()
        }
    }
    var compactWidth: CompactWidth {
        didSet {
            UserDefaults.standard.set(compactWidth.rawValue, forKey: "compactWidth")
            rebuildTimeline()
            render()
        }
    }
    /// Avance donnée aux paroles de tous les morceaux, en secondes.
    var globalOffset: TimeInterval {
        didSet {
            UserDefaults.standard.set(globalOffset, forKey: "globalOffset")
            render()
        }
    }
    /// Avance propre au morceau en cours, conservée d'une écoute à l'autre.
    private(set) var songOffset: TimeInterval = 0

    @ObservationIgnored private let player: any PlayerSource
    @ObservationIgnored private let service = LyricsService()
    @ObservationIgnored private let activity = LiveActivityController()
    @ObservationIgnored private var clock = PlaybackClock()
    @ObservationIgnored private var lines: [LyricLine] = []
    @ObservationIgnored private var timeline = Timeline(lines: [], duration: 0, chunkLength: 20, rowLength: 30)
    @ObservationIgnored private var artwork: Artwork?
    @ObservationIgnored private var songStart = Date.distantPast
    @ObservationIgnored private var nextTrackCheck = Date.distantPast
    @ObservationIgnored private var napAssertion: (any NSObjectProtocol)?
    @ObservationIgnored private var pausedSince: Date?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?

    init(player: any PlayerSource) {
        self.player = player
        let defaults = UserDefaults.standard
        displayMode = defaults.string(forKey: "displayMode").flatMap(DisplayMode.init) ?? .liveActivity
        compactWidth = defaults.string(forKey: "compactWidth").flatMap(CompactWidth.init) ?? .narrow
        globalOffset = defaults.double(forKey: "globalOffset")
    }

    var statusText: String {
        switch status {
        case .idle: "Aucune lecture en cours"
        case .loading: "Recherche des paroles…"
        case .synced: hasWordTiming ? "Paroles synchronisées mot par mot" : "Paroles synchronisées par vers"
        case .instrumental: "Morceau instrumental"
        case .notFound: "Pas de paroles synchronisées"
        case .failed: "LRCLIB est injoignable"
        }
    }

    var menuBarText: String? {
        guard isPlaying, status == .synced, let currentLine else { return nil }
        return currentLine.count > 60 ? currentLine.prefix(59) + "…" : currentLine
    }

    // MARK: Cycle de vie

    func start() {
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
                let nextPoll = Date.now + (clock.isSettled ? Self.pollInterval : Self.fastPollInterval)
                // Entre deux relevés, on se réveille pile au prochain changement à afficher.
                while !Task.isCancelled, Date.now < nextPoll {
                    let wait = min(nextPoll.timeIntervalSinceNow, timeToNextEvent() ?? .infinity)
                    try? await Task.sleep(for: .seconds(max(wait, 0.02)), tolerance: .milliseconds(5))
                    render()
                }
            }
        }
    }

    func stop() async {
        loop?.cancel()
        lyricsTask?.cancel()
        artworkTask?.cancel()
        await activity.endNow()
    }

    func reloadLyrics() {
        guard let track else { return }
        loadLyrics(for: track, ignoringCache: true)
        render()
    }

    // MARK: Synchronisation

    var canAdjustSong: Bool { status == .synced }

    func adjustSong(by delta: TimeInterval) { setSongOffset(songOffset + delta) }

    func resetSong() { setSongOffset(0) }

    /// À appeler quand un vers commence : cale les paroles sur le début de vers le plus proche.
    func alignToLineStartingNow() {
        let heard = clock.position(at: .now) - Self.reactionTime
        guard let start = timeline.nearestStart(to: heard + globalOffset + songOffset) else { return }
        setSongOffset(start - heard - globalOffset)
    }

    private func setSongOffset(_ value: TimeInterval) {
        guard let track else { return }
        songOffset = (value * 100).rounded() / 100
        var offsets = UserDefaults.standard.dictionary(forKey: "songOffsets") ?? [:]
        offsets[Self.offsetKey(track)] = songOffset == 0 ? nil : songOffset
        UserDefaults.standard.set(offsets, forKey: "songOffsets")
        render()
    }

    private static func offsetKey(_ track: Track) -> String {
        "\(track.artist)|\(track.title)|\(Int(track.duration.rounded()))"
    }

    // MARK: Lecture

    private func refresh() {
        guard let reading = player.reading() else { return clear() }
        let jumped = clock.update(reading)
        isPlaying = reading.isPlaying
        pausedSince = isPlaying ? nil : (pausedSince ?? .now)

        if jumped || track == nil || Date.now >= nextTrackCheck {
            nextTrackCheck = .now + Self.trackCheckInterval
            guard let new = player.currentTrack() else { return clear() }
            if !new.isSameSong(as: track) {
                track = new
                songOffset = UserDefaults.standard.dictionary(forKey: "songOffsets")?[Self.offsetKey(new)] as? Double ?? 0
                activity.allowRestart()
                loadLyrics(for: new)
                loadArtwork(for: new)
            }
        }
        render()
    }

    private func clear() {
        lyricsTask?.cancel()
        artworkTask?.cancel()
        clock = PlaybackClock()
        isPlaying = false
        pausedSince = nil
        track = nil
        lines = []
        rebuildTimeline()
        artwork = nil
        status = .idle
        render()
    }

    /// Sans fenêtre, l'app serait ralentie par App Nap et les paroles prendraient du retard.
    private func updateAppNap() {
        if let napAssertion { ProcessInfo.processInfo.endActivity(napAssertion) }
        napAssertion = isPlaying
            ? ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Paroles synchronisées"
            )
            : nil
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
                switch result {
                case .synced(let source):
                    lines = LyricLine.parse(source)
                    rebuildTimeline()
                    status = timeline.cues.isEmpty ? .notFound : .synced
                case .instrumental: status = .instrumental
                case .notFound: status = .notFound
                }
            } catch {
                guard !Task.isCancelled else { return }
                log.error("Paroles : \(error.localizedDescription, privacy: .public)")
                status = .failed
            }
            render()
        }
    }

    private func rebuildTimeline() {
        hasWordTiming = lines.contains { !$0.words.isEmpty }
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
            let original = player.artwork()
            let loaded = await Artwork.load(from: original, track: track)
            guard !Task.isCancelled else { return }
            artwork = loaded
            render()
        }
    }

    // MARK: Affichage

    /// Position dans les paroles au moment où la mise à jour envoyée à `now` sera visible.
    private func lyricPosition(at now: Date) -> TimeInterval {
        let latency = isPlaying ? Self.displayLatency : 0
        return clock.position(at: now) + latency + globalOffset + songOffset
    }

    private func timeToNextEvent() -> TimeInterval? {
        guard isPlaying, status == .synced else { return nil }
        let position = lyricPosition(at: .now)
        return timeline.nextEvent(after: position).map { $0 - position }
    }

    private func render() {
        let now = Date.now
        guard let track else {
            currentLine = nil
            activity.show(nil)
            return
        }

        let position = lyricPosition(at: now)
        let frame = status == .synced ? timeline.frame(at: position) : nil
        let text = frame?.cue.text ?? (status == .loading ? "…" : track.title)
        if currentLine != text { currentLine = text }

        let pausedTooLong = pausedSince.map { now.timeIntervalSince($0) > Self.pauseTimeout } ?? false
        guard displayMode.showsActivity, !pausedTooLong else {
            activity.show(nil)
            return
        }

        // En pause, tout ce qui est déjà chanté est rempli et rien ne bouge.
        let frozen = isPlaying ? nil : Timeline.Window(from: position, until: position)
        let plain = [LyricsAttributes.Segment(id: 0, text: text, strips: [])]
        let index = frame?.cue.id ?? 0
        let songStart = stableStart(at: now)
        activity.show(.init(
            title: track.title,
            artist: track.artist,
            artwork: artwork?.thumbnail,
            accent: artwork?.accent,
            previous: frame == nil ? [] : rows(timeline.cues[..<index].filter { !$0.isBreak }.suffix(Self.previousCount)),
            currentID: frame?.cue.id ?? -1,
            current: frame?.cue.rows.map { segment($0, font: .expandedLyric) } ?? plain,
            currentWindow: window(frozen ?? frame?.rowsWindow),
            next: frame == nil ? [] : rows(timeline.cues[(index + 1)...].lazy.filter { !$0.isBreak }.prefix(Self.nextCount)),
            compact: frame.map { frame in
                (compactWidth == .wide ? frame.chunk.halves : [frame.chunk]).map { segment($0, font: .compactLyric) }
            } ?? plain,
            compactWindow: window(frozen ?? frame?.chunkWindow),
            isSynced: frame != nil,
            start: songStart,
            end: songStart + max(track.duration, 1),
            pausedAt: pausedSince
        ))
    }

    private func rows(_ cues: some Sequence<Cue>) -> [LyricsAttributes.Row] {
        cues.map { .init(id: $0.id, text: $0.text) }
    }

    private func window(_ window: Timeline.Window?) -> LyricsAttributes.Window {
        .init(from: milliseconds(window?.from ?? 0), until: milliseconds(window?.until ?? 0))
    }

    /// Convertit les mots minutés en bandes, d'après la largeur réelle du texte.
    private func segment(_ segment: TimedSegment, font: NSFont) -> LyricsAttributes.Segment {
        let text = segment.text
        func width(_ count: Int) -> Double {
            NSAttributedString(string: String(text.prefix(count)), attributes: [.font: font]).size().width
        }
        let total = max(width(text.count), 1)
        var position = 0.0
        var strips: [[Int]] = []
        for part in segment.parts {
            let target = width(part.upTo) / total * 1000
            // Les notes longues sont coupées : macOS limite la durée d'une animation.
            let pieces = max(1, Int((part.end - part.start).rounded(.up)))
            let duration = (part.end - part.start) / Double(pieces)
            for piece in 1...pieces {
                let end = position + (target - position) * Double(piece) / Double(pieces)
                strips.append([Int(end.rounded()), milliseconds(part.start + duration * Double(piece - 1)), milliseconds(duration)])
            }
            position = target
        }
        return .init(id: milliseconds(segment.start), text: text, strips: strips)
    }

    private func milliseconds(_ time: TimeInterval) -> Int { Int((time * 1000).rounded()) }

    /// Début du morceau, pour la barre de progression. Les petites variations sont ignorées
    /// pour ne pas renvoyer l'état à chaque relevé.
    private func stableStart(at now: Date) -> Date {
        let reference = pausedSince ?? now
        let measured = reference - clock.position(at: reference)
        if abs(measured.timeIntervalSince(songStart)) > 0.3 { songStart = measured }
        return songStart
    }
}

@MainActor
extension NSFont {
    static let compactLyric = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    static let expandedLyric = NSFont.systemFont(ofSize: 22, weight: .bold)
}
