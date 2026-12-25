import AppKit
import SwiftUI

@main
struct MenuBarLyricsApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(engine: delegate.engine)
        } label: {
            MenuBarLabel(engine: delegate.engine)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let engine = LyricsEngine(
        player: CommandLine.arguments.contains("--demo") ? DemoPlayer() : MusicPlayer()
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        engine.start()
    }

    /// Un clic sur l'activité en direct ouvre l'app via son URL : on renvoie vers Musique.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MusicPlayer.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    /// Sans cela, l'activité resterait affichée après la fermeture de l'app.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await engine.stop()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
