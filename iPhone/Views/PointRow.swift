import SwiftUI

/// 정리 한 줄. 글자를 아주 크게 쓰면 시각을 글 아래로 내린다.
struct PointRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let text: String
    let source: SourceLink?
    let show: ([Int]) -> Void

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.m))
        layout {
            Text(text).font(Typo.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            if let source { SourceButton(source: source, show: show) }
        }
    }
}
