import NotetakerKit
import SwiftUI

struct MemoSection: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    @State private var memo: String

    init(item: MeetingItem) {
        self.item = item
        _memo = State(initialValue: item.memo)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionTitle(text: "메모")
            // 보이지 않는 글이 높이를 정하고, 그 위에 편집기를 얹어 내용만큼 늘어나게 한다
            Text(memo.isEmpty ? "이 회의에 덧붙일 말" : memo + " ")
                // 편집기는 한글 줄 간격이 글보다 넓다
                .scaledText(15, spacing: 5)
                .foregroundStyle(.tertiary)
                .opacity(memo.isEmpty ? 1 : 0)
                .padding(.bottom, Space.s)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
                .accessibilityHidden(true)
                .overlay {
                    TextEditor(text: $memo)
                        .scaledText(15)
                        .scrollContentBackground(.hidden)
                        .scrollDisabled(true)
                        .padding(.horizontal, -5)
                        .accessibilityLabel("메모")
                }
        }
        .onChange(of: item.memo) { memo = item.memo }
        // 저장하기 전에 앱을 끄거나 회의를 지워도 남게 치는 글을 모델에 둔다
        .onChange(of: memo) { model.typeMemo(item.id, memo) }
        .task(id: memo) {
            // 치는 동안에는 저장하지 않는다
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { model.saveMemo(item.id, memo) }
        }
        .onDisappear { model.saveMemo(item.id, memo) }
    }
}
