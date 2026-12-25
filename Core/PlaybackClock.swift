import Foundation

struct PlaybackReading {
    var isPlaying: Bool
    var position: TimeInterval
    var date: Date
}

/// Uses the median of the last readings, because Music sometimes answers late.
struct PlaybackClock {
    private static let sampleCount = 5
    private static let jumpThreshold: TimeInterval = 0.35

    private(set) var isPlaying = false
    private var starts: [Date] = []
    private var pausedPosition: TimeInterval = 0

    var isSettled: Bool { !isPlaying || starts.count >= Self.sampleCount }

    /// Returns `true` if playback jumped: seek, pause, resume or new song.
    mutating func update(_ reading: PlaybackReading) -> Bool {
        let drift = abs(reading.position - position(at: reading.date))
        let jumped = isPlaying != reading.isPlaying || drift > Self.jumpThreshold
        isPlaying = reading.isPlaying
        pausedPosition = reading.position
        if jumped { starts = [] }
        starts = (starts + [reading.date - reading.position]).suffix(Self.sampleCount)
        return jumped
    }

    func position(at date: Date) -> TimeInterval {
        guard isPlaying, !starts.isEmpty else { return pausedPosition }
        return max(0, date.timeIntervalSince(starts.sorted()[starts.count / 2]))
    }
}
