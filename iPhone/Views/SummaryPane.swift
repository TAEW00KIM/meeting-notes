import NotetakerKit
import SwiftUI

struct SummaryPane: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem
    let show: ([Int]) -> Void
    let rename: () -> Void
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Button(action: rename) { Text(item.meeting.title).font(Typo.title).multilineTextAlignment(.leading) }
                        .buttonStyle(.plain).accessibilityAddTraits(.isHeader).accessibilityHint("제목을 바꿉니다")
                    Text("\(item.meeting.startedAt.dayText) \(item.meeting.timeAndLength)\(maker)").font(Typo.meta).foregroundStyle(.secondary)
                    if item.meeting.status == .ready, let line = model.mac.line(item.meeting) { Text(line).font(Typo.meta).foregroundStyle(.secondary) }
                }
                if let summary = item.summary { content(summary) }
                MeetingState(item: item)
                MemoSection(item: item, position: $position)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.m)
        }
        .scrollPosition($position)
        .scrollDismissesKeyboard(.interactively)
    }

    private var maker: String { item.summary.map { $0.model == SampleMeeting.maker ? ", 예시로 넣은 회의" : $0.isByClaude ? ", 맥의 Claude가 정리" : ", Gemini가 정리" } ?? "" }

    @ViewBuilder private func content(_ summary: MeetingSummary) -> some View {
        points("요약", summary.overview)
        if !summary.actions.isEmpty {
            let palette = SpeakerPalette(item)
            SummarySection(title: "할 일") {
                ForEach(summary.actions.enumerated(), id: \.offset) { index, action in
                    ActionRow(action: action, palette: palette, source: source(action.text, action.sources), show: show) { model.setDone(item.id, action: index, $0) }
                }
            }
        }
        points("결정한 것", summary.decisions)
        ForEach(summary.topics.enumerated(), id: \.offset) { _, topic in points(topic.title, topic.points) }
    }

    @ViewBuilder private func points(_ title: String, _ points: [MeetingSummary.Point]) -> some View {
        if !points.isEmpty {
            SummarySection(title: title) {
                ForEach(points.enumerated(), id: \.offset) { _, point in PointRow(text: point.text, source: source(point.text, point.sources), show: show) }
            }
        }
    }

    /// 근거가 여럿이면 내용이 가장 가까운 문장
    private func source(_ text: String, _ ids: [Int]) -> SourceLink? {
        TranscriptAssembler.closest(to: text, among: item.transcript.filter { ids.contains($0.id) }).map { SourceLink(time: $0.start, segments: [$0.id] + ids) }
    }
}
