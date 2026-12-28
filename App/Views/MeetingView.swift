import NotetakerKit
import SwiftUI

/// 회의 하나: 왼쪽은 정리, 오른쪽은 받아쓴 글. 정리의 시각을 누르면 글의 그 자리로 간다.
struct MeetingView: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    /// 처음에는 정리를 넓게 두고, 자리를 잡은 뒤에는 끌어서 넓힐 수 있게 푼다
    @State private var sideLimit = 440.0
    @State private var target: TranscriptTarget?
    @State private var isConfirmingDelete = false
    @State private var isRedoing = false

    var body: some View {
        HSplitView {
            SummaryColumn(item: item, show: show)
                .frame(minWidth: 400, idealWidth: 720, maxWidth: .infinity, maxHeight: .infinity)
            TranscriptColumn(item: item, target: target)
                .frame(minWidth: 300, idealWidth: 420, maxWidth: sideLimit, maxHeight: .infinity)
        }
        .task { try? await Task.sleep(for: .milliseconds(300)); sideLimit = 1200 }
        .navigationTitle(item.meeting.title)
        .toolbar(removing: .title)
        .toolbar {
            ToolbarSpacer(.fixed)
            ToolbarItem { ReceiptButton(item.meeting, in: item.folder, transcript: item.transcript, summary: item.summary, all: model.items.map(\.meeting)) }
            ToolbarItem {
                Button("정리 복사", systemImage: "doc.on.doc") { model.copyMarkdown(item.id) }
                    .help("Markdown으로 복사")
                    .keyboardShortcut("c", modifiers: [.command, .shift])
            }
            ToolbarItem {
                Menu("더 보기", systemImage: "ellipsis") {
                    Button("\(model.method.name)로 다시 정리") { model.resummarize(item.id) }.disabled(item.meeting.status != .ready || item.transcript.isEmpty)
                    Button("다시 받아쓰고 사람 나누기…") { isRedoing = true }.disabled(item.meeting.status != .ready)
                    Toggle("이 맥에서만", isOn: Binding(get: { !Outbound.allows(item.meeting) }, set: { model.setStaysLocal(item.id, $0) }))
                        .help("켜면 녹음도 글도 밖으로 보내지 않고 정리도 하지 않습니다. 이미 한 정리는 그대로 둡니다")
                    Button("받아쓴 글 복사") { model.copyTranscript(item.id) }.disabled(item.transcript.isEmpty)
                    Button("Finder에서 보기") { model.showInFinder(item.id) }
                    Divider()
                    Button("회의 삭제", role: .destructive) { isConfirmingDelete = true }.disabled(item.meeting.status != .ready)
                }
            }
        }
        .sheet(isPresented: $isRedoing) { RedoSheet(item: item) }
        .confirmationDialog("\"\(item.meeting.title)\" 회의를 휴지통으로 옮길까요?", isPresented: $isConfirmingDelete) {
            Button("휴지통으로 옮기기", role: .destructive) { model.moveToTrash(item.id) }
        } message: {
            Text("녹음, 받아쓴 글, 정리가 함께 옮겨집니다.")
        }
    }

    private func show(_ sources: [Int]) { target = TranscriptTarget(segments: sources) }
}
