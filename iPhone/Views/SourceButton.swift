import NotetakerKit
import SwiftUI

/// 근거가 나온 시각. 누르면 받아쓴 글의 그 자리로 간다.
struct SourceButton: View {
    let source: SourceLink
    let show: ([Int]) -> Void

    var body: some View {
        Button { show(source.segments) } label: {
            // 줄 간격은 그대로 두고 누르는 자리만 넓힌다
            Text(Timecode.string(source.time)).font(Typo.time).foregroundStyle(.secondary).padding(12).contentShape(.rect).padding(-12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(Timecode.string(source.time)) 원문 보기")
    }
}
