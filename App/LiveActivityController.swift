import ActivityKit
import AppKit
import Observation

// Apple ne déclare pas Activity comme Sendable, alors que ses méthodes async s'exécutent hors du
// fil principal. L'app n'y accède que depuis LiveActivityController, donc sans accès concurrent.
extension Activity: @retroactive @unchecked Sendable {}

/// Démarre, met à jour et termine l'unique activité en direct de l'app.
@MainActor @Observable
final class LiveActivityController {
    typealias State = LyricsAttributes.ContentState

    private(set) var problem: String?

    @ObservationIgnored private var activity: Activity<LyricsAttributes>?
    @ObservationIgnored private var lastState: State?
    @ObservationIgnored private var blocked = false
    @ObservationIgnored private var pending: State??
    @ObservationIgnored private var worker: Task<Void, Never>?

    /// Affiche `state`, ou retire l'activité si `nil`. Seul le dernier état demandé compte.
    func show(_ state: State?) {
        let state = state?.fittingSizeLimit()
        guard state != lastState else { return }
        lastState = state
        pending = .some(state)
        guard worker == nil else { return }
        worker = Task {
            while let next = pending {
                pending = nil
                await apply(next)
            }
            worker = nil
        }
    }

    /// Autorise une nouvelle tentative après un refus ou une fermeture par l'utilisateur.
    func allowRestart() {
        blocked = false
        lastState = nil
    }

    func endNow() async {
        pending = nil
        await worker?.value
        await end()
    }

    /// Termine les activités laissées par une exécution précédente (plantage, arrêt forcé).
    func endLeftovers() async {
        for leftover in Activity<LyricsAttributes>.activities {
            await leftover.end(nil, dismissalPolicy: .immediate)
        }
    }

    private func apply(_ state: State?) async {
        guard let state else { return await end() }
        let content = ActivityContent(state: state, staleDate: nil)

        if let activity {
            switch activity.activityState {
            case .active, .stale, .pending:
                await activity.update(content)
                return
            case .dismissed:
                // Fermée à la main : on attend le prochain morceau.
                self.activity = nil
                blocked = true
            case .ended:
                // Limite de durée atteinte : on en recrée une.
                self.activity = nil
            @unknown default:
                self.activity = nil
            }
        }
        if !blocked { await start(content) }
    }

    private func start(_ content: ActivityContent<State>) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            blocked = true
            problem = "Activités en direct désactivées dans Réglages Système"
            return
        }
        // macOS n'accepte une nouvelle activité que d'une app « au premier plan », ce qu'une app
        // sans fenêtre n'est jamais. Une fenêtre visible suffit, même transparente et sans focus.
        let window = Self.makeForegroundWindow()
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        var failure: any Error = ActivityAuthorizationError.visibility
        for _ in 0..<10 {
            // Le système met un instant à constater que la fenêtre est visible.
            try? await Task.sleep(for: .milliseconds(150))
            do {
                activity = try Activity.request(attributes: LyricsAttributes(), content: content, pushType: nil)
                problem = nil
                log.info("Activité démarrée")
                return
            } catch ActivityAuthorizationError.visibility {
                continue
            } catch {
                failure = error
                break
            }
        }
        blocked = true
        problem = "Activité refusée : \(failure.localizedDescription)"
        log.error("Activité refusée : \(String(describing: failure), privacy: .public)")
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

    private func end() async {
        let ending = activity
        activity = nil
        await ending?.end(nil, dismissalPolicy: .immediate)
    }
}
