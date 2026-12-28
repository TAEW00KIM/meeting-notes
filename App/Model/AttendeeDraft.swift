import NotetakerKit

/// 치는 중인 참석자 이름. 다 치기 전에 녹음을 시작하거나 창을 닫아도 남게 화면 밖(모델)에 둔다.
struct AttendeeDraft: Equatable {
    var attendees = Attendees()
    var mine = ""
    var remote = ""

    /// 치던 글까지 넣은 참석자
    var settled: Attendees {
        var result = attendees
        result.add(mine, isRemote: false)
        result.add(remote, isRemote: true)
        return result
    }

    mutating func settle() { self = AttendeeDraft(attendees: settled) }
}
