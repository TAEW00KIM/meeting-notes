import NotetakerKit
import SwiftUI

struct SpeakerNameEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let name: String
    /// 바로 고를 수 있는 참석자 이름
    var names: [String] = []
    let rename: (String) -> Void
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("\(name)의 이름").bold()
            if !names.isEmpty {
                Text("참석자를 누르면 바로 붙습니다").font(.callout).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), alignment: .leading)], alignment: .leading, spacing: Space.s) {
                    ForEach(names, id: \.self) { attendee in
                        Button { pick(attendee) } label: { Text(attendee).lineLimit(1).frame(maxWidth: .infinity) }.help("\(attendee)(으)로 정하기")
                    }
                }
                .accessibilityLabel("참석자")
            }
            HStack {
                TextField("이름", text: $draft, prompt: Text(name)).textFieldStyle(.roundedBorder).onSubmit(save)
                if !model.usedNames.isEmpty {
                    Menu("쓰던 이름") { ForEach(model.usedNames, id: \.self) { used in Button(used) { draft = used } } }.fixedSize()
                }
            }
            HStack {
                Button("나로 지정", action: useMe).disabled(name == SpeakerNames.me)
                Spacer()
                Button("저장", action: save).buttonStyle(.borderedProminent)
            }
            Text("이 회의에서 같은 사람으로 나뉜 말과 할 일의 담당이 모두 바뀝니다. 비워 두면 처음 이름으로 돌아갑니다.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(Space.m)
        .frame(width: 300)
        .onAppear { draft = SpeakerNames.isPlaceholder(name) ? "" : name }
    }

    private func save() {
        rename(draft)
        dismiss()
    }

    private func useMe() { pick(SpeakerNames.me) }

    private func pick(_ name: String) {
        rename(name)
        dismiss()
    }
}
