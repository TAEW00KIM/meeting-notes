import NotetakerKit
import SwiftUI

/// 근거가 나온 시각. 근거가 여럿이면 내용이 가장 가까운 줄의 시각을 보인다. 누르면 받아쓴 글의 그 자리로 간다.
struct SourceButton: View {
    let text: String
    let sources: [Int]
    let transcript: [Segment]
    let show: ([Int]) -> Void
    @State private var isHovered = false

    var body: some View {
        if let best = TranscriptAssembler.closest(to: text, among: transcript.filter { sources.contains($0.id) }) {
            Button(Timecode.string(best.start)) { show([best.id] + sources) }
                .buttonStyle(.plain)
                .monospacedDigit().scaledText(12)
                .foregroundStyle(isHovered ? AnyShapeStyle(Color.brand) : AnyShapeStyle(.secondary))
                .underline(isHovered)
                .onHover { isHovered = $0 }
                .help("받아쓴 글에서 보기: \(best.text)")
                .accessibilityLabel("\(Timecode.string(best.start)) 원문 보기")
        }
    }
}
