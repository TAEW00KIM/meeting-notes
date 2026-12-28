import NotetakerKit
import SwiftUI

struct MemoSection: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    @Binding var position: ScrollPosition
    @State private var memo: String
    @FocusState private var isWriting: Bool

    init(item: MeetingItem, position: Binding<ScrollPosition>) {
        self.item = item
        _position = position
        _memo = State(initialValue: item.memo)
    }

    var body: some View {
        SummarySection(title: "메모") {
            TextField("이 회의에 덧붙일 말", text: $memo, axis: .vertical).lineLimit(2...).focused($isWriting).accessibilityLabel("메모")
        }
        .modifier(FollowTyping(text: memo, isWriting: isWriting, position: $position))
        .onChange(of: item.memo) { memo = item.memo }
        .onChange(of: memo) { model.typeMemo(item.id, memo) }
        .task(id: memo) {
            // 치는 동안에는 저장하지 않는다
            try? await Task.sleep(for: Typing.pause)
            if !Task.isCancelled { model.saveMemo(item.id, memo) }
        }
        .onDisappear { model.saveMemo(item.id, memo) }
    }
}
