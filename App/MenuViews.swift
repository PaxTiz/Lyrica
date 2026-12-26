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
            if let isFavorite = engine.isFavorite {
                Button(isFavorite ? "Remove from Favorites" : "Add to Favorites") {
                    engine.setFavorite(!isFavorite, forSong: track.title)
                }
            }
        }
        if !engine.playlists.isEmpty {
            Menu("Add to Playlist") {
                ForEach(engine.playlists) { playlist in
                    Button { engine.add(to: playlist) } label: {
                        if engine.addedPlaylists.contains(playlist.id) {
                            Label(playlist.name, systemImage: "checkmark")
                        } else {
                            Text(playlist.name)
                        }
                    }
                }
            }
        }
        if let problem = engine.playlistProblem {
            Text(problem)
        }
        Text(engine.status.label)
        if let problem = engine.activityProblem {
            Text(problem)
        }
        if engine.needsAutomationPermission {
            Button("Allow Access to Music…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            }
        }

        Divider()

        Picker("Display", selection: $engine.displayMode) {
            ForEach(DisplayMode.allCases) { Text($0.label).tag($0) }
        }
        Picker("Activity Width", selection: $engine.compactWidth) {
            ForEach(CompactWidth.allCases) { Text($0.label).tag($0) }
        }
        .disabled(!engine.displayMode.showsActivity)
        Menu("Sync") {
            Section("This Song: \(Self.format(engine.songOffset))") {
                Button("Align with the Line Starting Now") { engine.alignWithLineStartingNow() }
                    .disabled(!engine.isPlaying)
                Button("Show Lyrics Earlier") { engine.adjustSongOffset(by: 0.1) }
                Button("Show Lyrics Later") { engine.adjustSongOffset(by: -0.1) }
                Button("Reset") { engine.resetSongOffset() }
            }
            .disabled(!engine.status.isSynced)
            Section("All Songs: \(Self.format(engine.globalOffset))") {
                Button("Show Lyrics Earlier") { engine.globalOffset += 0.1 }
                Button("Show Lyrics Later") { engine.globalOffset -= 0.1 }
                Button("Reset") { engine.globalOffset = 0 }
            }
        }
        Button("Search for Lyrics Again") { engine.reloadLyrics() }
            .disabled(engine.track == nil)

        Divider()

        Button("Quit") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private static func format(_ offset: TimeInterval) -> String {
        let style = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(1...2))
            .sign(strategy: .always(includingZero: false))
        return "\(offset.formatted(style)) s"
    }
}
