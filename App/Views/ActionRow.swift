import NotetakerKit
import SwiftUI

struct ActionRow: View {
    @Environment(\.textScale) private var scale
    let action: MeetingSummary.Action
    var palette = SpeakerPalette(names: [])
    let setDone: (Bool) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Button(action.isDone ? "끝냄" : "아직", systemImage: action.isDone ? "checkmark.circle.fill" : "circle") { setDone(!action.isDone) }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .scaledText(16)
                .foregroundStyle(action.isDone ? AnyShapeStyle(Color.brand) : AnyShapeStyle(.secondary))
                .scaledFrame(width: SummaryColumn.gutter, alignment: .leading)
                .contentShape(.rect)
                .accessibilityLabel(action.text)
                .accessibilityValue(action.isDone ? "끝냄" : "아직")
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(action.text)
                    .scaledText(15, spacing: 4)
                    .strikethrough(action.isDone)
                    .foregroundStyle(action.isDone ? .secondary : .primary)
                    .textSelection(.enabled)
                if action.owner != nil || action.due != nil { details }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var details: some View {
        HStack(spacing: Space.m) {
            if let owner = action.owner {
                HStack(spacing: 6 * scale) {
                    if let color = palette.color(owner) { Circle().fill(color).scaledFrame(width: 7, height: 7) }
                    Text(owner)
                }
            }
            if let due = action.due { Text(due).foregroundStyle(action.isDone ? .secondary : .primary) }
        }
        .scaledText(13)
        .foregroundStyle(.secondary)
    }
}
