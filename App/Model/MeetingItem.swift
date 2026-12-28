import Foundation
import NotetakerKit

struct MeetingItem: Identifiable, Equatable {
    var meeting: Meeting
    let folder: MeetingStore.Folder
    var transcript: [Segment] = []
    var summary: MeetingSummary?
    var memo = ""
    /// 아이폰에서 온 회의면 있다
    var phone: PhoneMark?
    /// 받아쓰는 중일 때만 0에서 1 사이
    var progress: Double?

    var id: UUID { meeting.id }
    /// 받아쓴 글과 이름을 고칠 수 있는지. 정리하는 동안에는 글이 바뀌지 않는다.
    var canEdit: Bool { [.ready, .summarizing].contains(meeting.status) }
}
