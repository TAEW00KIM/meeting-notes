import NotetakerKit
import SwiftUI

/// 제목과 줄글 목록. 줄마다 근거가 되는 시각이 붙는다.
struct PointList: View {
    @Environment(\.textScale) private var scale
    let title: String
    let points: [MeetingSummary.Point]
    let transcript: [Segment]
    let show: ([Int]) -> Void

    var body: some View {
        if !points.isEmpty {
            VStack(alignment: .leading, spacing: 10 * scale) {
                SectionTitle(text: title)
                ForEach(points.enumerated(), id: \.offset) { _, point in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Circle().fill(.tertiary).scaledFrame(width: 5, height: 5)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                            .scaledFrame(width: SummaryColumn.gutter, alignment: .leading)
                        Text(point.text).scaledText(15, spacing: 4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        SourceButton(text: point.text, sources: point.sources, transcript: transcript, show: show).padding(.leading, Space.m)
                    }
                }
            }
        }
    }
}
