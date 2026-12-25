import Foundation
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

    static let defaultLeadTime: TimeInterval = 0.2
    private static let pollInterval: TimeInterval = 2
    private static let pauseTimeout: TimeInterval = 120
    /// Longueur d'une ligne dans la vue étendue.
    private static let expandedLength = 28

    private(set) var track: Track?
    private(set) var status = Status.idle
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
            render()
        }
    }
    /// Avance donnée aux paroles, en secondes.
    var leadTime: TimeInterval {
        didSet {
            UserDefaults.standard.set(leadTime, forKey: "leadTime")
            render()
        }
    }

    @ObservationIgnored private let player: any PlayerSource
    @ObservationIgnored private let service = LyricsService()
    @ObservationIgnored private let activity = LiveActivityController()
    @ObservationIgnored private var snapshot: PlayerSnapshot?
    @ObservationIgnored private var lines: [LyricLine] = []
    @ObservationIgnored private var artwork: Artwork?
    @ObservationIgnored private var songStart = Date.distantPast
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
        leadTime = defaults.object(forKey: "leadTime") as? Double ?? Self.defaultLeadTime
    }

    var statusText: String {
        switch status {
        case .idle: "Aucune lecture en cours"
        case .loading: "Recherche des paroles…"
        case .synced: "Paroles synchronisées (LRCLIB)"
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
        player.onChange = { [weak self] in self?.refresh() }
        loop = Task { [weak self] in
            await self?.activity.endLeftovers()
            while !Task.isCancelled {
                guard let self else { return }
                needsAutomationPermission = await !player.prepare()
                refresh()
                let nextPoll = Date.now + Self.pollInterval
                // Entre deux lectures de la position, on se réveille pile au changement de ligne.
                while !Task.isCancelled, Date.now < nextPoll {
                    let wait = min(nextPoll.timeIntervalSinceNow, timeToNextChange() ?? .infinity)
                    try? await Task.sleep(for: .seconds(max(wait, 0.02)))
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
        loadLyrics(for: track)
        render()
    }

    // MARK: Lecture

    private func refresh() {
        let new = player.snapshot()
        snapshot = new
        isPlaying = new?.isPlaying ?? false
        pausedSince = new == nil || isPlaying ? nil : (pausedSince ?? .now)

        if let new, !new.track.isSameSong(as: track) {
            track = new.track
            activity.allowRestart()
            loadLyrics(for: new.track)
            loadArtwork(for: new.track)
        } else if new == nil, track != nil {
            track = nil
            lyricsTask?.cancel()
            artworkTask?.cancel()
            lines = []
            artwork = nil
            status = .idle
        }
        render()
    }

    /// Sans fenêtre, l'app serait ralentie par App Nap et les paroles prendraient du retard.
    private func updateAppNap() {
        if let napAssertion { ProcessInfo.processInfo.endActivity(napAssertion) }
        napAssertion = isPlaying
            ? ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Paroles synchronisées")
            : nil
    }

    private func loadLyrics(for track: Track) {
        lyricsTask?.cancel()
        lines = []
        status = .loading
        lyricsTask = Task {
            do {
                let result = if let embedded = player.embeddedLyrics {
                    LyricsResult.synced(embedded)
                } else {
                    try await service.lyrics(for: track)
                }
                guard !Task.isCancelled else { return }
                switch result {
                case .synced(let source):
                    lines = LRC.insertingBreaks(in: LRC.parse(source))
                    status = lines.isEmpty ? .notFound : .synced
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

    private func lyricPosition(at now: Date) -> TimeInterval? {
        snapshot.map { $0.position(at: now) + leadTime }
    }

    /// Ce qui est affiché à un instant donné, avec les étapes de remplissage du vers.
    private struct Frame {
        var index: Int?
        var line: [TimedText]
        var compact: [TimedText]
        var steps: [FillStep]
    }

    private func frame(at position: TimeInterval) -> Frame {
        let index = LRC.index(at: position, in: lines)
        let line = segments(at: index, maxLength: Self.expandedLength)
        let pieces = segments(at: index, maxLength: compactWidth.maxLength)
            .map { compactWidth == .wide ? LRC.halves(of: $0, ratio: 0.5) : [$0] }
        return Frame(
            index: index,
            line: line,
            compact: pieces.last { $0[0].start <= position } ?? pieces[0],
            steps: LRC.fillSteps(for: line + pieces.joined())
        )
    }

    /// Délai avant le prochain changement visible : vers, segment ou étape de remplissage.
    private func timeToNextChange() -> TimeInterval? {
        guard isPlaying, status == .synced, let position = lyricPosition(at: .now) else { return nil }
        let frame = frame(at: position)
        let nextLine = lines.dropFirst((frame.index ?? -1) + 1).first?.time
        let nextStep = frame.steps.first { $0.start > position }?.start
        return [nextLine, nextStep].compactMap(\.self).min().map { $0 - position }
    }

    /// Vers `index` découpé et minuté. `nil` désigne l'introduction, avant le premier vers.
    private func segments(at index: Int?, maxLength: Int) -> [TimedText] {
        let start = index.map { lines[$0].time } ?? 0
        let text = index.map { lines[$0].text } ?? ""
        let next = lines.dropFirst((index ?? -1) + 1).first?.time ?? max(track?.duration ?? 0, start + 1)
        guard !text.isEmpty else {
            return [TimedText(text: LyricsAttributes.ContentState.breakText, start: start, end: max(next, start + 0.3))]
        }
        let duration = LRC.singingDuration(of: text, until: next - start)
        return LRC.segments(text, start: start, duration: duration, maxLength: maxLength)
    }

    /// Date de début du morceau. Les relevés de position varient de quelques millisecondes :
    /// on garde la valeur précédente tant que l'écart est inaudible, pour ne pas tout renvoyer.
    private func stableStart(of snapshot: PlayerSnapshot, at now: Date) -> Date {
        let measured = (pausedSince ?? now) - snapshot.position(at: now)
        if abs(measured.timeIntervalSince(songStart)) > 0.25 { songStart = measured }
        return songStart
    }

    private func render() {
        let now = Date.now
        guard let snapshot, let position = lyricPosition(at: now) else {
            currentLine = nil
            activity.show(nil)
            return
        }

        let isSynced = status == .synced
        let title = [TimedText(text: status == .loading ? "…" : snapshot.track.title, start: 0, end: 1)]
        let frame = isSynced ? frame(at: position) : Frame(index: nil, line: title, compact: title, steps: [])
        let text = frame.line.map(\.text).joined(separator: " ")
        if currentLine != text { currentLine = text }

        let pausedTooLong = pausedSince.map { now.timeIntervalSince($0) > Self.pauseTimeout } ?? false
        guard displayMode.showsActivity, !pausedTooLong else {
            activity.show(nil)
            return
        }

        let songStart = stableStart(of: snapshot, at: now)
        let lyricStart = songStart - leadTime
        func dated(_ segments: [TimedText]) -> [LyricsAttributes.Segment] {
            segments.map { .init(text: $0.text, start: lyricStart + $0.start, end: lyricStart + $0.end) }
        }
        let step = frame.steps.last { $0.start <= position }
        let sung = lines.enumerated().filter { !$0.element.text.isEmpty }
        activity.show(.init(
            title: snapshot.track.title,
            artist: snapshot.track.artist,
            artwork: artwork?.thumbnail,
            accent: artwork?.accent,
            previous: sung.last { $0.offset < frame.index ?? 0 }.map { .init(id: $0.offset, text: $0.element.text) },
            currentID: frame.index ?? -1,
            current: dated(frame.line),
            next: isSynced ? sung.filter { $0.offset > frame.index ?? -1 }.prefix(2).map { .init(id: $0.offset, text: $0.element.text) } : [],
            compact: dated(frame.compact),
            isSynced: isSynced,
            fillTo: pausedSince ?? lyricStart + (step?.fillTo ?? 0),
            fillDuration: pausedSince == nil ? step?.duration ?? 0 : 0,
            start: songStart,
            end: songStart + max(snapshot.track.duration, 1),
            pausedAt: pausedSince
        ))
    }
}
