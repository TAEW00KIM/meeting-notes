import NotetakerKit
import SwiftUI

/// 처리 중인 일, 실패한 까닭, 알려야 할 것
struct MeetingState: View {
    @Environment(AppModel.self) private var model
    let item: MeetingItem

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if item.meeting.status != .ready {
                HStack(spacing: Space.s) {
                    ProgressView()
                    MeetingStatusText(item: item)
                }
                .foregroundStyle(.secondary)
                if item.isSplitting { SplittingHint().foregroundStyle(.secondary) }
            } else if let problem = item.meeting.problem {
                Text(problem).foregroundStyle(.secondary).textSelection(.enabled)
                if item.transcript.isEmpty {
                    if !item.folder.recordings.isEmpty { Button("다시 받아쓰기") { model.retranscribe(item.id, people: item.meeting.people, staysLocal: item.meeting.staysLocal ?? true) } }
                } else if Outbound.allows(item.meeting), model.route.summary != nil {
                    Button("다시 정리") { model.resummarize(item.id) }
                } else {
                    SummaryGuide(item: item, showsReason: false)
                }
            } else if item.summary == nil, !item.transcript.isEmpty {
                SummaryGuide(item: item)
            }
            if item.meeting.status == .ready, let notice = item.meeting.notice {
                Text(notice).foregroundStyle(.secondary)
                if item.meeting.missedCloud, model.route.audio { Button("Gemini로 다시 받아쓰기") { model.retranscribe(item.id, people: item.meeting.people, staysLocal: false) } }
            }
        }
    }
}
