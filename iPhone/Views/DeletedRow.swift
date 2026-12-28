import NotetakerKit
import SwiftUI

struct DeletedRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let meeting: DeletedMeeting
    let restore: () -> Void

    var body: some View {
        // 글씨가 크면 단추를 아래로 내린다
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.m))
        layout {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(meeting.meeting.title).font(Typo.section)
                Group {
                    Text("\(meeting.meeting.startedAt.dayText) \(meeting.meeting.timeAndLength)")
                    Text(meeting.daysLeft().map { "\($0)일 남음" } ?? "자동으로 지워지지 않음")
                }
                .font(Typo.meta).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button("되살리기", action: restore).buttonStyle(.borderless)
        }
        .padding(.vertical, Space.xs)
    }
}
