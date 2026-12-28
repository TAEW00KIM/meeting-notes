import NotetakerKit
import SwiftUI

struct MeetingSidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let hits = MeetingSearch.hits(in: model.items, for: model.query)
        List(selection: $model.selection) {
            ForEach(MeetingSearch.byDay(hits)) { day in
                Section(day.title) {
                    ForEach(day.hits) { hit in SidebarRow(hit: hit) }
                }
            }
        }
        .overlay { if hits.isEmpty, !model.query.isEmpty { ContentUnavailableView.search } }
    }
}
