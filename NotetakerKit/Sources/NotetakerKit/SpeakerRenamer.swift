import Foundation

/// 화자 이름을 바꿨을 때 이미 만든 정리에도 새 이름을 쓴다.
public enum SpeakerRenamer {
    public static func rename(_ summary: MeetingSummary, from old: String, to new: String) -> MeetingSummary {
        guard old != new, !new.isEmpty else { return summary }
        func points(_ items: [MeetingSummary.Point]) -> [MeetingSummary.Point] {
            items.map { .init(text: replace($0.text, old, new), sources: $0.sources) }
        }
        var result = summary
        result.overview = points(summary.overview)
        result.decisions = points(summary.decisions)
        result.topics = summary.topics.map { .init(title: replace($0.title, old, new), points: points($0.points)) }
        for index in result.actions.indices {
            result.actions[index].text = replace(result.actions[index].text, old, new)
            if result.actions[index].owner == old { result.actions[index].owner = new }
        }
        return result
    }

    /// 글 속의 이름을 바꾸고 뒤따르는 조사를 맞춘다. "나"는 "하나"나 "나중에"에도 들어 있어 글에서는 바꾸지 않는다.
    private static func replace(_ text: String, _ old: String, _ new: String) -> String {
        guard old.count >= 2, text.contains(old) else { return text }
        var result = "", rest = text[...]
        while let range = rest.range(of: old) {
            result += rest[..<range.lowerBound]
            rest = rest[range.upperBound...]
            // "화자 1"을 바꿀 때 "화자 12"는 다른 사람이다
            guard !(old.last?.isNumber == true && rest.first?.isNumber == true) else { result += old; continue }
            result += new
            for (closed, open) in particles {
                guard let used = [closed, open].first(where: { rest.hasPrefix($0) }) else { continue }
                let next = rest.dropFirst(used.count).first
                guard next.map({ !$0.isLetter }) ?? true else { continue }
                result += endsClosed(new) ? closed : open
                rest = rest.dropFirst(used.count)
                break
            }
        }
        return result + rest
    }

    private static let particles = [("이", "가"), ("은", "는"), ("을", "를"), ("과", "와")]

    private static func endsClosed(_ name: String) -> Bool {
        guard let scalar = name.unicodeScalars.last, (0xAC00...0xD7A3).contains(scalar.value) else { return false }
        return (scalar.value - 0xAC00) % 28 != 0
    }
}
