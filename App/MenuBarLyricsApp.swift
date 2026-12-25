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

    /// Clicking the Live Activity opens the app's URL: show Music instead.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MusicPlayer.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await engine.stop()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
