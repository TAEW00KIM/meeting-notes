import NotetakerKit
import SwiftUI

struct GlossarySettings: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var saved = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("한 줄에 하나씩 적으세요. 영어 용어는 \"Redis = 레디스\"처럼 읽는 소리를 함께 적으면 바르게 고칩니다.").foregroundStyle(.secondary)
            TextEditor(text: $text).font(.body.monospaced()).border(.separator)
        }
        .padding(Space.m)
        .onAppear {
            text = model.store.glossaryText
            saved = text
        }
        .task(id: text) {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { save() }
        }
        .onDisappear(perform: save)
    }

    private func save() {
        guard text != saved else { return }
        model.saveGlossary(text)
        saved = text
    }
}
