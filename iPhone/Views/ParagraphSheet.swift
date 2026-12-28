import NotetakerKit
import SwiftUI

/// 문단 하나를 듣고 고친다. 말한 사람과 글은 문장마다 바꿀 수 있다.
struct ParagraphSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MeetingItem
    let paragraph: Paragraph
    @State private var drafts: [SentenceDraft]

    init(item: MeetingItem, paragraph: Paragraph) {
        self.item = item
        self.paragraph = paragraph
        _drafts = State(initialValue: (paragraph.segments + paragraph.asides).sorted { $0.start < $1.start }.map(SentenceDraft.init))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("여기부터 듣기", systemImage: "play.fill") { model.play(item, from: paragraph.start) }
                    if drafts.count > 1 { SpeakerPicker(title: "모두 이 사람으로", choices: choices, speaker: everyone) }
                }
                ForEach($drafts) { $draft in
                    Section {
                        TextField("문장", text: $draft.text, axis: .vertical).accessibilityLabel("문장")
                        SpeakerPicker(title: "말한 사람", choices: choices, speaker: Binding($draft.speaker))
                        if let raw = draft.raw, raw != draft.text { Button("처음 받아쓴 글로 되돌리기") { draft.text = raw } }
                    }
                }
                .disabled(item.meeting.status != .ready)
                Section {} footer: { Text("정리는 바뀌지 않습니다. 필요하면 \"다시 정리\"를 누르세요.") }
            }
            .navigationTitle("\(Timecode.string(paragraph.start)) 문단")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        model.edit(item.id, drafts)
                        dismiss()
                    }
                }
            }
        }
    }

    private var choices: [SpeakerPicker.Choice] {
        TranscriptEditor.speakers(in: item.transcript).map { .init(speaker: $0, name: item.meeting.names.label($0) ?? "처음 사람") }
            + [.init(speaker: TranscriptEditor.newPerson(in: item.transcript, isRemote: paragraph.speaker.isRemote), name: "새로운 사람")]
    }

    /// 문장마다 다르면 아무것도 고르지 않은 것으로 보인다.
    private var everyone: Binding<Speaker?> {
        Binding {
            Set(drafts.map(\.speaker)).count == 1 ? drafts.first?.speaker : nil
        } set: { speaker in
            guard let speaker else { return }
            for index in drafts.indices { drafts[index].speaker = speaker }
        }
    }
}
