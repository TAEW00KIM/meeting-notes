import NotetakerKit
import SwiftUI

struct MeetingListView: View {
    @Environment(AppModel.self) private var model
    @State private var isPicking = false
    @State private var showsSettings = false
    @State private var deleting: MeetingItem?

    var body: some View {
        @Bindable var model = model
        let days = MeetingSearch.byDay(MeetingSearch.hits(in: model.items, for: model.query))
        NavigationStack(path: $model.path) {
            List {
                ForEach(days) { day in
                    Section(day.title) {
                        ForEach(day.hits) { hit in
                            NavigationLink(value: Route.meeting(hit.id)) { MeetingRow(hit: hit) }
                                .swipeActions {
                                    // 물어본 뒤에 지우므로 destructive 역할은 주지 않는다. 주면 답하기 전에 줄이 사라진다
                                    Button("삭제", systemImage: "trash") { deleting = hit.item }.tint(.red).disabled(hit.item.meeting.status != .ready)
                                }
                        }
                    }
                }
                if !model.items.isEmpty, !model.deleted.isEmpty, model.query.isEmpty {
                    Section {
                        NavigationLink(value: Route.deleted) {
                            Label { Text("최근 삭제") } icon: { Image(systemName: "trash").foregroundStyle(.secondary) }.badge(model.deleted.count)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .overlay { if model.items.isEmpty { EmptyMeetings(hasDeleted: !model.deleted.isEmpty) { isPicking = true } } else if days.isEmpty { ContentUnavailableView.search } }
            .navigationTitle("회의노트")
            .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "제목, 정리, 받아쓴 글")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("설정", systemImage: "gearshape") { showsSettings = true } }
                ToolbarItem(placement: .primaryAction) { Button("파일 가져오기", systemImage: "square.and.arrow.down") { isPicking = true } }
            }
            .safeAreaBar(edge: .bottom) { RecordBar() }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .meeting(let id): MeetingView(id: id)
                case .deleted: DeletedView()
                }
            }
            .confirmationDialog("회의를 삭제할까요?", isPresented: isDeleting, titleVisibility: .visible, presenting: deleting) { item in
                Button("삭제", role: .destructive) { model.delete(item.id) }
            } message: { Text("\"\($0.meeting.title)\"\n최근 삭제에 30일 동안 남습니다.") }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: AppModel.importTypes) { result in
            switch result {
            case .success(let url): model.askToImport(url)
            case .failure(let error): model.alert = "파일을 열지 못했습니다. \(error.localizedDescription)"
            }
        }
        .onOpenURL { url in
            showsSettings = false
            model.showsRecorder = false
            model.askToImport(url)
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .sheet(isPresented: Binding { model.isNew } set: { if !$0 { model.closeWelcome() } }) { WelcomeView() }
        .sheet(item: $model.importing) { ImportSheet(request: $0) }
        .sheet(isPresented: $model.showsRecorder) { if let recorder = model.recorder { RecordingView(recorder: recorder).modifier(ProblemAlert()) } }
        .modifier(ProblemAlert(isActive: !model.showsRecorder))
        .modifier(RememberVoice(owner: model.owner))
    }

    private var isDeleting: Binding<Bool> { Binding { deleting != nil } set: { if !$0 { deleting = nil } } }
}
