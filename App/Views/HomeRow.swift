import NotetakerKit
import SwiftUI

struct HomeRow: View {
    let hit: MeetingSearch.Hit

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(hit.item.meeting.title).font(.system(size: 15, weight: .medium))
                Spacer()
                MeetingStatusText(item: hit.item).foregroundStyle(.secondary)
            }
            if let line = hit.snippet ?? hit.item.summary?.overview.first?.text ?? hit.item.transcript.first?.text {
                Text(line).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Space.s)
        .contentShape(.rect)
    }
}
