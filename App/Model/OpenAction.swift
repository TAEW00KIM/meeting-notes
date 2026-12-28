import AppKit
import NotetakerKit
import Observation
import UniformTypeIdentifiers

/// 회의에서 나온 할 일 하나
struct OpenAction: Identifiable, Equatable {
    struct ID: Hashable { let meeting: UUID; let index: Int }

    let id: ID
    let action: MeetingSummary.Action

    /// 아직 끝내지 않은 일. 내가 맡은 것을 앞에 둔다.
    static func list(of item: MeetingItem) -> [OpenAction] {
        let open = (item.summary?.actions ?? []).enumerated().filter { !$0.element.isDone }
            .map { OpenAction(id: .init(meeting: item.id, index: $0.offset), action: $0.element) }
        return open.filter { $0.action.owner == "나" } + open.filter { $0.action.owner != "나" }
    }
}
