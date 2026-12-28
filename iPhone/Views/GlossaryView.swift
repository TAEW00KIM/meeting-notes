import SwiftUI

struct GlossaryView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var saved = ""

    var body: some View {
        Form {
            Section {
                TextField("Redis = 레디스", text: $text, axis: .vertical).lineLimit(8...).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel("용어")
            } footer: {
                Text("한 줄에 하나씩 적으세요. 영어 용어는 \"Redis = 레디스\"처럼 읽는 소리를 함께 적으면 바르게 고칩니다.")
            }
        }
        .navigationTitle("용어 사전")
        .onAppear {
            text = model.store.glossaryText
            saved = text
        }
        .task(id: text) {
            try? await Task.sleep(for: Typing.pause)
            if !Task.isCancelled { save() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in save() }
        .onDisappear(perform: save)
    }

    private func save() {
        guard text != saved, model.saveGlossary(text) else { return }
        saved = text
    }
}
