import Foundation
import Testing

struct PlaybackClockTests {
    private let origin = Date(timeIntervalSince1970: 1_000)

    @Test func ignoresOneLateReading() {
        var clock = PlaybackClock()
        for (second, error) in [(0.0, 0.0), (2, 0.01), (4, 0.2), (6, 0), (8, -0.01)] {
            _ = clock.update(.init(isPlaying: true, position: second + 10 - error, date: origin + second))
        }
        #expect(clock.isSettled)
        #expect(abs(clock.position(at: origin + 10) - 20) < 0.02)
    }

    @Test func followsSeeksImmediately() {
        var clock = PlaybackClock()
        _ = clock.update(.init(isPlaying: true, position: 10, date: origin))
        let jumpedWhilePlaying = clock.update(.init(isPlaying: true, position: 12, date: origin + 2))
        let jumpedAfterSeek = clock.update(.init(isPlaying: true, position: 90, date: origin + 4))
        #expect(!jumpedWhilePlaying && jumpedAfterSeek)
        #expect(clock.position(at: origin + 5) == 91)
    }

    @Test func stopsWhilePaused() {
        var clock = PlaybackClock()
        _ = clock.update(.init(isPlaying: false, position: 30, date: origin))
        #expect(clock.position(at: origin + 50) == 30)
    }
}
