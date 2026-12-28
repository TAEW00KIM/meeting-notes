import Foundation

extension MeetingSummary {
    /// 정리를 맡긴 뒤 바꾼 이름을, 맡길 때의 이름으로 쓰인 새 정리에 입힌다.
    public func renamed(_ speakers: Set<Speaker>, from old: SpeakerNames, to new: SpeakerNames) -> MeetingSummary {
        renamed(speakers.compactMap { speaker in
            guard let before = old.label(speaker), let after = new.label(speaker) else { return nil }
            return (before, after)
        })
    }

    /// 두 사람의 이름을 서로 바꿔도 섞이지 않게 임시 이름을 거친다.
    func renamed(_ names: [(old: String, new: String)]) -> MeetingSummary {
        let changes = names.filter { $0.old != $0.new }.sorted { $0.old.count > $1.old.count }  // "정하린"을 "하린"보다 먼저 바꾼다
        var result = self
        for (index, change) in changes.enumerated() { result = SpeakerRenamer.rename(result, from: change.old, to: "\u{E000}\(index)\u{E001}") }
        for (index, change) in changes.enumerated() { result = SpeakerRenamer.rename(result, from: "\u{E000}\(index)\u{E001}", to: change.new) }
        return result
    }
}
