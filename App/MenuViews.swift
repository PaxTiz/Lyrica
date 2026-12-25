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

    private static func format(_ offset: TimeInterval) -> String {
        "\(offset.formatted(.number.precision(.fractionLength(1...2)).sign(strategy: .always(includingZero: false)))) s"
    }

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
        Menu("Synchronisation") {
            Section("Ce morceau : \(Self.format(engine.songOffset))") {
                Button("Caler sur le vers qui commence maintenant") { engine.alignToLineStartingNow() }
                    .disabled(!engine.isPlaying)
                Button("Paroles plus tôt") { engine.adjustSong(by: 0.1) }
                Button("Paroles plus tard") { engine.adjustSong(by: -0.1) }
                Button("Réinitialiser") { engine.resetSong() }
            }
            .disabled(!engine.canAdjustSong)
            Section("Tous les morceaux : \(Self.format(engine.globalOffset))") {
                Button("Paroles plus tôt") { engine.globalOffset += 0.1 }
                Button("Paroles plus tard") { engine.globalOffset -= 0.1 }
                Button("Réinitialiser") { engine.globalOffset = 0 }
            }
        }
        Button("Rechercher à nouveau les paroles") { engine.reloadLyrics() }
            .disabled(engine.track == nil)

        Divider()

        Button("Quitter") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
