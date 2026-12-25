import ActivityKit
import AppKit
import Observation

// Apple does not mark Activity as Sendable, although its async methods run off the main thread.
// Only LiveActivityController uses it, so there is no concurrent access.
extension Activity: @retroactive @unchecked Sendable {}

@MainActor @Observable
final class LiveActivityController {
    private(set) var problem: String?

    @ObservationIgnored private var activity: Activity<LyricsAttributes>?
    @ObservationIgnored private var state: LyricsState?
    @ObservationIgnored private var needsUpdate = false
    @ObservationIgnored private var isBlocked = false
    @ObservationIgnored private var worker: Task<Void, Never>?

    func show(_ newState: LyricsState?) {
        let newState = newState?.fittingSizeLimit()
        if newState != state {
            state = newState
            needsUpdate = true
        }
        guard needsUpdate, worker == nil else { return }
        worker = Task {
            while needsUpdate {
                needsUpdate = false
                await apply(state)
            }
            worker = nil
        }
    }

    func allowRestart() {
        isBlocked = false
        needsUpdate = true
    }

    func endNow() async {
        needsUpdate = false
        await worker?.value
        await end()
    }

    func endLeftovers() async {
        for leftover in Activity<LyricsAttributes>.activities {
            await leftover.end(nil, dismissalPolicy: .immediate)
        }
    }

    private func apply(_ state: LyricsState?) async {
        guard let state else { return await end() }
        let content = ActivityContent(state: state, staleDate: nil)

        if let activity {
            switch activity.activityState {
            case .active, .stale, .pending:
                await activity.update(content)
                return
            case .dismissed:
                // Closed by the user: wait for the next song.
                isBlocked = true
            case .ended:
                break
            @unknown default:
                break
            }
            self.activity = nil
        }
        if !isBlocked { await start(content) }
    }

    private func start(_ content: ActivityContent<LyricsState>) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            isBlocked = true
            problem = "Live Activities are turned off in System Settings"
            return
        }
        // macOS only accepts new activities from foreground apps, which an app without windows never is.
        // A visible window is enough, even if it is transparent and not focused.
        let window = Self.makeForegroundWindow()
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        var failure: any Error = ActivityAuthorizationError.visibility
        for _ in 0..<10 {
            // The system takes a moment to notice the window.
            try? await Task.sleep(for: .milliseconds(150))
            do {
                activity = try Activity.request(attributes: LyricsAttributes(), content: content, pushType: nil)
                problem = nil
                log.info("Activity started")
                return
            } catch ActivityAuthorizationError.visibility {
                continue
            } catch {
                failure = error
                break
            }
        }
        isBlocked = true
        problem = "Live Activity refused: \(failure.localizedDescription)"
        log.error("Activity refused: \(String(describing: failure), privacy: .public)")
    }

    private func end() async {
        let ending = activity
        activity = nil
        await ending?.end(nil, dismissalPolicy: .immediate)
    }

    private static func makeForegroundWindow() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.alphaValue = 0.01
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }
}
