import Foundation

/// 정리에 넘기는 것. 음성은 들어 있지 않다.
public struct SummaryRequest: Sendable {
    public var transcript: [Segment]
    public var memo: String
    public var glossary: Glossary
    public var date: Date
    public var names: SpeakerNames
    /// 적어 둔 참석자. 이름을 모르는 화자가 누구인지 짐작하는 데만 쓴다
    public var attendees: Attendees

    public init(transcript: [Segment], memo: String, glossary: Glossary, date: Date, names: SpeakerNames = SpeakerNames(), attendees: Attendees = Attendees()) {
        self.transcript = transcript
        self.memo = memo
        self.glossary = glossary
        self.date = date
        self.names = names
        self.attendees = attendees
    }
}

/// 회의를 정리하는 모델. Gemini 말고 다른 것을 쓰려면 이 프로토콜만 구현한다.
/// 보내기 직전마다 `Outbound.check()`를 부른다.
public protocol SummaryProvider: Sendable {
    func summarize(_ request: SummaryRequest) async throws -> MeetingSummary
}

/// 모델이 돌려준 것을 원문과 맞춰 보고, 근거가 없는 것을 뺀다.
public enum SummaryChecker {
    public static func check(_ summary: MeetingSummary, against request: SummaryRequest) -> MeetingSummary {
        let segments = Dictionary(request.transcript.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let known = squeeze(
            request.transcript.flatMap { [$0.text, $0.raw ?? ""] }.joined(separator: " ") + " " + request.memo
                + " " + request.glossary.terms.map(\.written).joined(separator: " ")
        )
        let speakers = Set(request.transcript.compactMap { request.names.label($0.speaker) })

        func valid(_ sources: [Int]) -> [Int] {
            var seen = Set<Int>()
            return sources.filter { segments[$0] != nil && seen.insert($0).inserted }.sorted()
        }
        func points(_ items: [MeetingSummary.Point]) -> [MeetingSummary.Point] {
            items.compactMap { item in
                let sources = valid(item.sources)
                let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return sources.isEmpty || text.isEmpty ? nil : MeetingSummary.Point(text: text, sources: sources)
            }
        }
        func owner(_ name: String?) -> String? {
            guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
            if speakers.contains(name) { return name }
            // 이 회의에 없는 화자나 상대 번호, "나"는 지어낸 것이다
            if name == SpeakerNames.me || name == "상대" || SpeakerNames.isPlaceholder(name) { return nil }
            return name.count >= 2 && known.contains(squeeze(name)) ? name : nil
        }
        func due(_ phrase: String?, _ sources: [Int]) -> String? {
            guard let phrase = phrase?.trimmingCharacters(in: .whitespacesAndNewlines), !squeeze(phrase).isEmpty else { return nil }
            let cited = sources.compactMap { segments[$0] }.flatMap { [$0.text, $0.raw ?? ""] }.joined(separator: " ")
            let corrected = DueDate.corrected(phrase)
            return isSaid(corrected, in: cited) || isSaid(phrase, in: cited) ? corrected : nil
        }

        var result = summary
        result.overview = points(summary.overview)
        result.decisions = points(summary.decisions)
        result.actions = summary.actions.compactMap { action in
            let sources = valid(action.sources)
            guard !sources.isEmpty, !action.text.isEmpty else { return nil }
            return MeetingSummary.Action(text: action.text, owner: owner(action.owner), due: due(action.due, sources), sources: sources)
        }
        result.topics = summary.topics.compactMap { topic in
            let points = points(topic.points)
            return points.isEmpty ? nil : MeetingSummary.Topic(title: topic.title, points: points)
        }
        return result
    }

    /// 기한이 그 말 그대로 나왔는지 본다. 받아쓰기가 "이번 주"를 "일본 주"로 적는 일이 있어서,
    /// 숫자와 요일이 글자 그대로 있고 나머지 소리가 거의 같으면 나온 말로 인정한다.
    static func isSaid(_ phrase: String, in text: String) -> Bool {
        let wanted = squeeze(phrase), said = squeeze(text)
        if said.contains(wanted) { return true }
        let fixed = phrase.matches(of: /[0-9]+|[월화수목금토일]요일/).map { String($0.output) }
        guard wanted.count >= 5, !fixed.isEmpty, fixed.allSatisfy(said.contains) else { return false }
        let target = Jamo.split(wanted), letters = said.map { Jamo.split(String($0)) }
        for length in (wanted.count - 1)...(wanted.count + 1) where length <= letters.count {
            for start in 0...(letters.count - length)
            where Jamo.distance(Array(letters[start..<start + length].joined()), target, limit: 0.15) <= 0.15 { return true }
        }
        return false
    }

    private static func squeeze(_ text: String) -> String {
        text.filter { $0.isLetter || $0.isNumber }.lowercased()
    }
}
