import NotetakerKit
import SwiftUI

/// 누르면 고칠 수 있는 제목.
/// 세로로 늘어나는 TextField는 여러 줄일 때 둘째 줄부터 그리지 않아서(macOS 27.3) 평소에는 글로 보인다.
struct MeetingTitle: View {
    let title: String
    let rename: (String) -> Void
    @State private var draft = ""
    @State private var isEditing = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isEditing {
                TextField("제목", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .onAppear { isFocused = true }
                    .onSubmit(finish)
                    .onExitCommand { isEditing = false }
                    .onChange(of: isFocused) { if !isFocused { finish() } }
                    // 고치다가 다른 회의를 눌러도 고친 제목을 남긴다
                    .onDisappear(perform: finish)
            } else {
                Button(action: edit, label: { Text(title).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) })
                    .buttonStyle(.plain)
                    .help("눌러서 제목 바꾸기")
                    .accessibilityHint("제목을 바꿉니다")
            }
        }
        .scaledText(26, weight: .bold)
    }

    private func edit() {
        draft = title
        isEditing = true
    }

    private func finish() {
        guard isEditing else { return }
        isEditing = false
        rename(draft)
    }
}
