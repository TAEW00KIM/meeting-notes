import SwiftUI

struct SegmentTextEditor: View {
    @Environment(\.dismiss) private var dismiss
    let text: String
    let save: (String) -> Void
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("받아쓴 글 고치기").bold()
            TextEditor(text: $draft).scaledText(14).frame(height: 96).padding(Space.xs).border(.separator)
            HStack {
                Text("정리는 바뀌지 않습니다. 필요하면 \"다시 정리\"를 누르세요.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("저장") {
                    save(draft)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(Space.m)
        .frame(width: 420)
        .onAppear { draft = text }
    }
}
