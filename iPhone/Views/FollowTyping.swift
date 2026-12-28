import SwiftUI

/// 스크롤 맨 아래에 있는 메모 칸을 칠 때, 치는 줄이 자판 뒤로 들어가지 않게 따라간다. 여러 줄로 늘어나는 칸은 스크롤이 저절로 따라가지 않는다.
struct FollowTyping: ViewModifier {
    let text: String
    let isWriting: Bool
    @Binding var position: ScrollPosition

    func body(content: Content) -> some View {
        content
            .onChange(of: text) { old, new in
                // 가운데를 고칠 때는 화면을 옮기지 않는다
                if isWriting, new.hasPrefix(old) { position.scrollTo(edge: .bottom) }
            }
            .task(id: isWriting) {
                guard isWriting else { return }
                // 자판이 다 올라온 뒤
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { withAnimation { position.scrollTo(edge: .bottom) } }
            }
    }
}
