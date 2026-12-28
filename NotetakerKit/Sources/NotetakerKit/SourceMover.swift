import Foundation

/// 다시 받아쓰면 마디 번호와 사람 번호가 바뀐다. 전에 한 정리의 근거와 이름을 같은 시각의 새 마디에 맞춘다.
enum SourceMover {
    /// 같은 시각에 말한 새 사람의 이름으로 바꾼다. 그대로 두면 담당이 남을 가리키거나 없는 사람이 된다.
    static func rename(_ summary: MeetingSummary, from old: [Segment], _ oldNames: SpeakerNames, to new: [Segment], _ newNames: SpeakerNames) -> MeetingSummary {
        var shared: [Speaker: [Speaker: Double]] = [:]
        for before in old {
            for after in new where after.start < before.end && after.end > before.start {
                shared[before.speaker, default: [:]][after.speaker, default: 0] += min(before.end, after.end) - max(before.start, after.start)
            }
        }
        return summary.renamed(shared.compactMap { speaker, found in
            guard let label = oldNames.label(speaker), let most = found.max(by: { $0.value < $1.value }), let name = newNames.label(most.key) else { return nil }
            return (label, name)
        })
    }

    static func move(_ summary: MeetingSummary, from old: [Segment], to new: [Segment]) -> MeetingSummary {
        let places = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func moved(_ sources: [Int]) -> [Int] {
            let found = sources.compactMap { places[$0] }.flatMap { segment in
                new.filter { $0.start < segment.end && $0.end > segment.start }.map(\.id)
            }
            return Array(Set(found)).sorted()
        }
        var result = summary
        for index in result.overview.indices { result.overview[index].sources = moved(result.overview[index].sources) }
        for index in result.decisions.indices { result.decisions[index].sources = moved(result.decisions[index].sources) }
        for index in result.actions.indices { result.actions[index].sources = moved(result.actions[index].sources) }
        for topic in result.topics.indices {
            for index in result.topics[topic].points.indices { result.topics[topic].points[index].sources = moved(result.topics[topic].points[index].sources) }
        }
        return result
    }
}
