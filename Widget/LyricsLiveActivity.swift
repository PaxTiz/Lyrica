import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LyricsWidgetBundle: WidgetBundle {
    var body: some Widget {
        LyricsLiveActivity()
    }
}

struct LyricsLiveActivity: Widget {
    private static let openURL = URL(string: "menubarlyrics://open")

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsAttributes.self) { context in
            LyricsCard(state: context.state)
                .padding(16)
                .background { ArtworkBackdrop(artwork: context.state.artwork) }
                .activityBackgroundTint(.black)
                .environment(\.colorScheme, .dark)
                .widgetURL(Self.openURL)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    LyricsCard(state: state)
                }
            } compactLeading: {
                CompactLeading(state: state)
            } compactTrailing: {
                CompactTrailing(state: state)
            } minimal: {
                ArtworkView(data: state.artwork, size: 18)
            }
            .keylineTint(state.accentColor)
            .widgetURL(Self.openURL)
        }
    }
}
