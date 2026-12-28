import NotetakerKit
import SwiftUI

struct SidebarRow: View {
    let hit: MeetingSearch.Hit

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(hit.item.meeting.title).fontWeight(.medium).lineLimit(2)
            if let snippet = hit.snippet {
                Text(snippet).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            } else {
                MeetingStatusText(item: hit.item).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, Space.xs)
    }
}
