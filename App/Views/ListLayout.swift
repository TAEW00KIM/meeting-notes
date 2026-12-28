import NotetakerKit
import SwiftUI

/// 왼쪽에 회의 목록이 늘 보이고, 오른쪽에 고른 회의가 열린다.
struct ListLayout: View {
    @Environment(AppModel.self) private var model
    let importFile: () -> Void

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            MeetingSidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
        } detail: {
            Group {
                if let item = model.item(model.selection) {
                    MeetingView(item: item).id(item.id)
                } else if model.items.isEmpty {
                    EmptyMeetings(importFile: importFile)
                } else {
                    ContentUnavailableView("회의를 고르세요", systemImage: "text.page")
                }
            }
            .toolbar { NewMeetingButtons(importFile: importFile) }
        }
        .searchable(text: $model.query, placement: .sidebar, prompt: "제목, 정리, 받아쓴 글")
        .onAppear { if model.selection == nil { model.selection = model.items.first?.id } }
    }
}
