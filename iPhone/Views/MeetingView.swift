import NotetakerKit
import SwiftUI

/// 회의 하나: 정리와 받아쓴 글. 정리의 시각을 누르면 글의 그 자리로 간다.
struct MeetingView: View {
    private enum Pane: String, CaseIterable { case summary = "정리", transcript = "받아쓴 글" }

    @Environment(AppModel.self) private var model
    let id: UUID
    /// 고르지 않았으면 정리를 보인다. 정리가 없고 만들 방법도 없으면 받아쓴 글을 보인다
    @State private var chosen: Pane?
    @State private var target: TranscriptTarget?
    @State private var isRedoing = false
    @State private var isDeleting = false
    @State private var isRenaming = false
    @State private var title = ""

    var body: some View {
        if let item = model.item(id) {
            let pane = chosen ?? (item.summary == nil && !item.transcript.isEmpty && model.route.summary == nil ? .transcript : .summary)
            Group {
                switch pane {
                case .summary: SummaryPane(item: item, show: show, rename: { rename(item) })
                case .transcript: TranscriptPane(item: item, target: target)
                }
            }
            .safeAreaBar(edge: .top) {
                Picker("보기", selection: Binding(get: { pane }, set: { chosen = $0 })) { ForEach(Pane.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented).padding(.horizontal, Space.m).padding(.bottom, Space.s)
            }
            .navigationTitle(pane == .summary ? "" : item.meeting.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem { ReceiptButton(item.meeting, in: item.folder, transcript: item.transcript, summary: item.summary, all: model.items.map(\.meeting)) }
                ToolbarItem {
                    Menu("내보내기", systemImage: "square.and.arrow.up") {
                        ShareLink("회의록 (Markdown)", item: MeetingNote(item: item), preview: SharePreview(item.meeting.title))
                        ShareLink("녹음", item: MeetingAudio(item: item), preview: SharePreview(item.meeting.title)).disabled(item.folder.recordings.isEmpty)
                    }
                    .disabled(item.meeting.status != .ready)
                }
                ToolbarItem {
                    Menu("더 보기", systemImage: "ellipsis") {
                        Button("제목 바꾸기", systemImage: "pencil") { rename(item) }
                        Button("다시 정리", systemImage: "list.bullet") { model.resummarize(id) }.disabled(item.meeting.status != .ready || item.transcript.isEmpty || model.route.summary == nil)
                        Button("다시 받아쓰고 사람 나누기", systemImage: "person.2") { isRedoing = true }.disabled(item.meeting.status != .ready || item.folder.recordings.isEmpty)
                        Toggle("이 아이폰에서만", systemImage: "iphone", isOn: Binding(get: { !Outbound.allows(item.meeting) }, set: { model.setStaysLocal(id, $0) }))
                        Divider()
                        Button("회의 삭제", systemImage: "trash", role: .destructive) { isDeleting = true }.disabled(item.meeting.status != .ready)
                    }
                }
            }
            .sheet(isPresented: $isRedoing) { RedoSheet(item: item) }
            .alert("제목 바꾸기", isPresented: $isRenaming) {
                TextField("제목", text: $title)
                Button("취소", role: .cancel) {}
                Button("저장") { model.rename(id, to: title) }
            }
            .confirmationDialog("회의를 삭제할까요?", isPresented: $isDeleting, titleVisibility: .visible) {
                Button("삭제", role: .destructive) { model.delete(id) }
            } message: { Text("최근 삭제에 30일 동안 남습니다.") }
        } else {
            ContentUnavailableView("삭제한 회의입니다", systemImage: "trash")
        }
    }

    private func show(_ sources: [Int]) {
        target = TranscriptTarget(segments: sources)
        chosen = .transcript
    }

    private func rename(_ item: MeetingItem) {
        title = item.meeting.title
        isRenaming = true
    }
}
