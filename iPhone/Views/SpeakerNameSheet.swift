import NotetakerKit
import SwiftUI

struct SpeakerNameSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MeetingItem
    let speaker: Speaker
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    private var name: String { item.meeting.names.label(speaker) ?? "처음 사람" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(name, text: $draft).focused($isFocused).onSubmit { save(draft) }.accessibilityLabel("이름")
                    if name != SpeakerNames.me { Button("나로 지정") { save(SpeakerNames.me) } }
                } footer: {
                    Text("이 회의에서 같은 사람으로 나뉜 말과 할 일의 담당이 모두 바뀝니다. 비워 두면 처음 이름으로 돌아갑니다.")
                }
                if !model.usedNames.isEmpty {
                    Section("쓰던 이름") { ForEach(model.usedNames, id: \.self) { used in Button(used) { save(used) } } }
                }
            }
            .navigationTitle("\(name)의 이름")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("저장") { save(draft) } }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            draft = SpeakerNames.isPlaceholder(name) ? "" : name
            isFocused = true
        }
    }

    private func save(_ name: String) {
        model.renameSpeaker(speaker, in: item.id, to: name)
        dismiss()
    }
}
