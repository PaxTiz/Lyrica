import AppKit
import SwiftUI

struct MenuBarLabel: View {
    let engine: LyricsEngine

    var body: some View {
        if engine.displayMode.showsMenuBarText, let line = engine.menuBarText {
            Text(line)
        } else {
            Image(systemName: "quote.bubble")
        }
    }
}

struct MenuContent: View {
    @Bindable var engine: LyricsEngine

    var body: some View {
        if let track = engine.track {
            Text(track.title)
            Text(track.artist)
        }
        Text(engine.statusText)
        if let problem = engine.activityProblem {
            Text(problem)
        }
        if engine.needsAutomationPermission {
            Button("Autoriser l'accès à Musique…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            }
        }

        Divider()

        Picker("Affichage", selection: $engine.displayMode) {
            ForEach(DisplayMode.allCases) { Text($0.label).tag($0) }
        }
        Picker("Largeur de l'activité", selection: $engine.compactWidth) {
            ForEach(CompactWidth.allCases) { Text($0.label).tag($0) }
        }
        .disabled(!engine.displayMode.showsActivity)
        Menu("Synchronisation : \(engine.leadTime.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always()))) s") {
            Button("Paroles plus tôt") { engine.leadTime += 0.2 }
            Button("Paroles plus tard") { engine.leadTime -= 0.2 }
            Button("Réinitialiser") { engine.leadTime = LyricsEngine.defaultLeadTime }
        }
        Button("Rechercher à nouveau les paroles") { engine.reloadLyrics() }
            .disabled(engine.track == nil)

        Divider()

        Button("Quitter") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
