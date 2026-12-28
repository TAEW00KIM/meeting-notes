import NotetakerKit
import SwiftUI

/// 첫 화면에 모든 회의와 남은 할 일이 보이고, 회의를 열면 창을 다 쓴다.
struct HomeLayoutView: View {
    @Environment(AppModel.self) private var model
    let importFile: () -> Void

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Group {
                if let item = model.item(model.selection) {
                    MeetingView(item: item).id(item.id)
                        .toolbar {
                            ToolbarItem(placement: .navigation) {
                                Button("전체 회의", systemImage: "chevron.backward") { model.selection = nil }
                                    .keyboardShortcut("[")
                            }
                        }
                } else if model.items.isEmpty {
                    EmptyMeetings(importFile: importFile)
                } else {
                    overview.searchable(text: $model.query, prompt: "제목, 정리, 받아쓴 글")
                }
            }
            .toolbar { NewMeetingButtons(importFile: importFile) }
        }
    }

    private var overview: some View {
        let hits = MeetingSearch.hits(in: model.items, for: model.query)
        let meetings = model.items.filter { !OpenAction.list(of: $0).isEmpty }
        return HSplitView {
            List {
                ForEach(MeetingSearch.byDay(hits)) { day in
                    Section(day.title) {
                        ForEach(day.hits) { hit in
                            Button { model.selection = hit.id } label: { HomeRow(hit: hit) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .overlay { if hits.isEmpty { ContentUnavailableView.search } }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)

            List {
                ForEach(meetings) { item in
                    let palette = SpeakerPalette(item)
                    Section {
                        ForEach(OpenAction.list(of: item)) { open in
                            ActionRow(action: open.action, palette: palette, setDone: { model.setDone(open.id, $0) }).padding(.vertical, Space.xs)
                        }
                    } header: {
                        Button(item.meeting.title) { model.selection = item.id }.buttonStyle(.plain)
                    }
                }
            }
            .overlay { if meetings.isEmpty { Text("남은 할 일이 없습니다").foregroundStyle(.secondary) } }
            .safeAreaInset(edge: .top, spacing: 0) {
                SectionTitle(text: "남은 할 일").frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Space.m).padding(.vertical, Space.s)
            }
            .frame(minWidth: 300, idealWidth: 400, maxWidth: 560, maxHeight: .infinity)
        }
        .navigationTitle("회의노트")
    }
}
