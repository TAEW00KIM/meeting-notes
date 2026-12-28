import NotetakerKit
import SwiftUI

struct SummaryColumn: View {
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale
    @Environment(\.openSettings) private var openSettings
    let item: MeetingItem
    let show: ([Int]) -> Void
    /// 점과 체크 표시가 앉는 왼쪽 칸. 구역마다 글의 시작 위치가 같다.
    static let gutter = 24.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28 * scale) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    MeetingTitle(title: item.meeting.title) { model.rename(item.id, to: $0) }
                    Text("\(item.meeting.startedAt.dayText) \(item.meeting.timeAndLength)\(item.phone == nil ? "" : ", 아이폰에서")").scaledText(13).foregroundStyle(.secondary)
                    if item.phone?.keptMine == true {
                        Text("이 맥에서 고친 회의라, 그 뒤 아이폰에서 고친 것은 반영하지 않았습니다.").scaledText(13).foregroundStyle(.secondary)
                    }
                }
                if item.meeting.status == .ready, let speaker = item.meeting.openGuesses.first?.speaker, let place = item.transcript.first(where: { $0.speaker == speaker }) {
                    Button("이름을 확인할 화자가 \(item.meeting.openGuesses.count)명 있습니다") { show([place.id]) }.buttonStyle(.borderless).scaledText(15).help("받아쓴 글에서 확인합니다")
                }
                if let summary = item.summary { content(summary) }
                state
                if let notice = item.meeting.notice {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(notice).foregroundStyle(.secondary)
                        if item.meeting.missedCloud, model.route.audio {
                            Button("Gemini로 다시 받아쓰기") { model.retranscribe(item.id, people: item.meeting.people, remotePeople: item.meeting.remotePeople, staysLocal: false) }
                        }
                    }
                }
                MemoSection(item: item)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.l)
        }
    }

    @ViewBuilder private func content(_ summary: MeetingSummary) -> some View {
        PointList(title: "요약", points: summary.overview, transcript: item.transcript, show: show)
        if !summary.actions.isEmpty {
            let palette = SpeakerPalette(item)
            VStack(alignment: .leading, spacing: 14 * scale) {
                SectionTitle(text: "할 일")
                ForEach(summary.actions.enumerated(), id: \.offset) { index, action in
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        ActionRow(action: action, palette: palette, setDone: { model.setDone(.init(meeting: item.id, index: index), $0) })
                        SourceButton(text: action.text, sources: action.sources, transcript: item.transcript, show: show)
                    }
                }
            }
        }
        PointList(title: "결정한 것", points: summary.decisions, transcript: item.transcript, show: show)
        ForEach(summary.topics.enumerated(), id: \.offset) { _, topic in
            PointList(title: topic.title, points: topic.points, transcript: item.transcript, show: show)
        }
    }

    @ViewBuilder private var state: some View {
        if item.meeting.status != .ready {
            HStack(spacing: Space.s) {
                ProgressView().controlSize(.small)
                MeetingStatusText(item: item)
            }
            .foregroundStyle(.secondary)
            if item.isSplitting { SplittingHint().foregroundStyle(.secondary) }
        } else if let problem = item.meeting.problem {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(problem).foregroundStyle(.secondary).textSelection(.enabled)
                if item.transcript.isEmpty {
                    Button("다시 받아쓰기") { model.retranscribe(item.id, people: item.meeting.people, remotePeople: item.meeting.remotePeople, staysLocal: item.meeting.staysLocal ?? true) }
                } else if Outbound.allows(item.meeting), model.route.summary != nil {
                    HStack {
                        Button("\(model.method.name)로 다시 정리") { model.resummarize(item.id) }
                        Button("설정 열기") {
                            model.settingsPage = .summary
                            openSettings()
                        }
                    }
                } else {
                    SummaryGuide(item: item, showsReason: false)
                }
            }
        } else if item.summary == nil, !item.transcript.isEmpty {
            SummaryGuide(item: item)
        }
    }
}
