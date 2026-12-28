import NotetakerKit
import SwiftUI

struct ActionRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let action: MeetingSummary.Action
    let palette: SpeakerPalette
    let source: SourceLink?
    let show: ([Int]) -> Void
    let setDone: (Bool) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s + Space.xs) {
            Button { setDone(!action.isDone) } label: {
                Image(systemName: action.isDone ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(action.isDone ? AnyShapeStyle(Color.brand) : AnyShapeStyle(.secondary)).padding(10).contentShape(.rect).padding(-10)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(action.text)
            .accessibilityValue(action.isDone ? "끝냄" : "아직")
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.m))
            layout {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(action.text).font(Typo.body).strikethrough(action.isDone).foregroundStyle(action.isDone ? .secondary : .primary)
                    if action.owner != nil || action.due != nil { details }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let source { SourceButton(source: source, show: show) }
            }
        }
        .sensoryFeedback(.selection, trigger: action.isDone)
    }

    private var details: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.m) { who; due }
            VStack(alignment: .leading, spacing: Space.xs) { who; due }
        }
        .font(Typo.meta)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder private var who: some View {
        if let owner = action.owner { SpeakerName(name: owner, color: palette.color(owner)) }
    }

    @ViewBuilder private var due: some View { if let due = action.due { Text(due) } }
}
