import NotetakerKit
import SwiftUI

/// 한쪽의 참석자와 인원. 이름을 적으면 그 수가 인원이 되고, 이름 없이 인원만 고를 수도 있다.
struct AttendeeSide: View {
    @Environment(AppModel.self) private var model
    let isRemote: Bool
    /// 가져온 파일. 내가 말했는지 알 수 없어 "나"를 세지 않는다
    var isFile = false
    @Binding var draft: AttendeeDraft
    @Binding var people: Int?
    @FocusState private var isWriting: Bool

    private var names: [String] { draft.attendees.names(isRemote: isRemote) }
    private var text: Binding<String> { isRemote ? $draft.remote : $draft.mine }
    private var prompt: String { isFile ? "말하는 사람 이름" : isRemote ? "화상 상대 이름" : "함께 있는 사람 이름" }
    private var recent: [String] { model.usedNames.filter { !draft.attendees.all.contains($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text(isFile ? "말하는 사람" : isRemote ? "화상 상대" : "내 쪽").fontWeight(.semibold)
                Spacer()
                PeoplePicker(title: isFile ? "말하는 사람 수" : isRemote ? "화상 상대 인원" : "내 쪽 인원", people: $people, automatic: automatic).labelsHidden().fixedSize()
            }
            if !isRemote, !isFile { Text("나").foregroundStyle(.secondary) }
            ForEach(names, id: \.self) { name in
                HStack {
                    Text(name)
                    Spacer()
                    Button("\(name) 빼기", systemImage: "xmark") { draft.attendees.remove(name) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary).help("빼기")
                }
            }
            HStack {
                TextField(prompt, text: text, prompt: Text(prompt))
                    .textFieldStyle(.roundedBorder)
                    .focused($isWriting)
                    .onSubmit(add)
                if !recent.isEmpty {
                    Menu("쓰던 이름") { ForEach(recent, id: \.self) { name in Button(name) { draft.attendees.add(name, isRemote: isRemote) } } }.fixedSize()
                }
            }
        }
    }

    /// 인원을 직접 고르지 않았을 때 보이는 말
    private var automatic: String {
        guard !isFile, let count = draft.attendees.people(isRemote: isRemote) else { return "인원 자동" }
        return isRemote ? "\(count)명" : "나까지 \(count)명"
    }

    private func add() {
        draft.settle()
        // 이름을 이어서 적을 수 있게 칸에 그대로 둔다
        isWriting = true
    }
}

/// 두 쪽의 참석자. 도구 막대, 녹음 화면, 다시 받아쓰기가 함께 쓴다.
struct AttendeeEditor: View {
    @Binding var draft: AttendeeDraft
    @Binding var mine: Int?
    @Binding var remote: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            AttendeeSide(isRemote: false, draft: $draft, people: $mine)
            Divider()
            AttendeeSide(isRemote: true, draft: $draft, people: $remote)
        }
    }
}

/// 누르면 참석자를 적는 단추. 적은 것이 단추에 짧게 보인다.
struct AttendeeButton<Extra: View>: View {
    @Binding var draft: AttendeeDraft
    @Binding var mine: Int?
    @Binding var remote: Int?
    @ViewBuilder var extra: Extra
    @State private var isOpen = false

    var body: some View {
        Button { isOpen.toggle() } label: {
            Label(PeopleText.label(draft.attendees, mine: mine, remote: remote), systemImage: "person.2").labelStyle(.titleAndIcon)
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: Space.m) {
                AttendeeEditor(draft: $draft, mine: $mine, remote: $remote)
                Text("이름은 적지 않아도 됩니다. 쉼표로 여러 명을 한 번에 적을 수 있습니다. 적으면 누가 말했는지 맞춰 보고, 확인한 뒤에만 이름을 붙입니다.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                extra
            }
            .padding(Space.m)
            .frame(width: 340)
        }
        // 넣지 않고 닫은 글도 이름으로 본다
        .onChange(of: isOpen) { if !isOpen { draft.settle() } }
    }
}
