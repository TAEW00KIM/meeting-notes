import ActivityKit
import SwiftUI
import WidgetKit

struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivity.self) { context in
            LockScreenRecorder(title: context.attributes.title, state: context.state, isStale: context.isStale)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RecorderStatus(state: context.state, isStale: context.isStale).font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RecorderTime(state: context.state).font(.title2).bold()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.phase != .finished { RecorderButtons(state: context.state) }
                }
            } compactLeading: {
                RecorderMark(state: context.state)
            } compactTrailing: {
                RecorderTime(state: context.state).frame(maxWidth: 56)
            } minimal: {
                RecorderMark(state: context.state)
            }
            .keylineTint(Color(.accent))
        }
    }
}
