import NotetakerKit
import SwiftUI

struct MeetingRow: View {
    let hit: MeetingSearch.Hit

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(hit.item.meeting.title).font(Typo.section)
            Group {
                if let snippet = hit.snippet { Text(snippet).lineLimit(3) } else { MeetingStatusText(item: hit.item) }
            }
            .font(Typo.meta).foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
    }
}
