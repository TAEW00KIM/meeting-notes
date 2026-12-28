import NotetakerKit
import SwiftUI

/// 말한 사람. 누르면 이 회의에서 쓸 이름을 바꾼다.
struct SpeakerLabel: View {
    let name: String
    let color: Color
    /// 바로 고를 수 있는 참석자 이름
    var names: [String] = []
    let rename: ((String) -> Void)?
    @Environment(\.textScale) private var scale
    @State private var isEditing = false

    var body: some View {
        if let rename {
            Button { isEditing = true } label: { label }
                .buttonStyle(.plain)
                .help("눌러서 이름 바꾸기")
                .accessibilityHint("이름을 바꿉니다")
                .popover(isPresented: $isEditing, arrowEdge: .leading) { SpeakerNameEditor(name: name, names: names, rename: rename) }
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: 6 * scale) {
            Circle().fill(color).scaledFrame(width: 8, height: 8)
            Text(name).scaledText(13, weight: .semibold)
        }
        .contentShape(.rect)
    }
}
