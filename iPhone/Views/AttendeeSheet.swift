import NotetakerKit
import SwiftUI

/// 참석자 이름과 인원을 적는 화면. 녹음은 그동안에도 이어진다.
struct AttendeeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: AttendeeDraft
    @Binding var people: Int?

    var body: some View {
        NavigationStack {
            Form { AttendeeSections(draft: $draft, people: $people) }
                .navigationTitle("참석자")
                .navigationBarTitleDisplayMode(.inline)
                // 넣지 않고 닫은 글도 이름으로 본다
                .onDisappear { draft.settle() }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 이름 칸, 쓰던 이름, 인원. 참석자 화면과 다시 받아쓰기가 함께 쓴다.
struct AttendeeSections: View {
    @Environment(AppModel.self) private var model
    @Binding var draft: AttendeeDraft
    @Binding var people: Int?
    /// 가져온 파일. 내가 말했는지 알 수 없어 "나"를 세지 않는다
    var isFile = false
    @FocusState private var isWriting: Bool

    private var recent: [String] { model.usedNames.filter { !draft.attendees.all.contains($0) } }

    var body: some View {
        Section {
            if !isFile { Text("나").foregroundStyle(.secondary) }
            ForEach(draft.attendees.all, id: \.self) { name in
                HStack {
                    Text(name)
                    Spacer()
                    Button("\(name) 빼기", systemImage: "xmark") { draft.attendees.remove(name) }.labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary).frame(minWidth: 44, minHeight: 32)
                }
            }
            HStack {
                TextField(isFile ? "말하는 사람 이름" : "함께 있는 사람 이름", text: $draft.mine).focused($isWriting).onSubmit {
                    draft.settle()
                    isWriting = true
                }
                if !draft.mine.isEmpty { Button("넣기") { draft.settle() }.buttonStyle(.borderless) }
            }
        } footer: {
            Text("이름은 적지 않아도 됩니다. 적으면 누가 말했는지 맞춰 보고, 확인한 뒤에만 이름을 붙입니다.")
        }
        Section { PeoplePicker(title: "인원", people: $people, automatic: isFile ? "자동" : draft.attendees.people(isRemote: false).map { "나까지 \($0)명" } ?? "자동") }
        if !recent.isEmpty { Section("쓰던 이름") { ForEach(recent, id: \.self) { name in Button(name) { draft.attendees.add(name, isRemote: false) } } } }
    }
}
