import Foundation

/// 한 사람이 이어서 한 말. 저장은 문장마다 하고(정리의 근거, 고치기, 듣기가 문장 번호를 쓴다) 보일 때만 묶는다.
public struct Paragraph: Sendable, Equatable, Identifiable {
    public var segments: [Segment]
    /// 말하는 동안 다른 사람이 넣은 "네", "음" 같은 맞장구
    public var asides: [Segment] = []

    public var id: Int { segments[0].id }
    public var speaker: Speaker { segments[0].speaker }
    public var start: Double { segments[0].start }
    public var text: String { segments.map(\.text).joined(separator: " ") }

    /// 이 길이를 넘긴 뒤 문장이 끝나면 문단을 바꾼다
    private static let length = 280
    /// 문장이 끝나지 않아도 여기서는 바꾼다
    private static let limit = 600
    /// 같은 사람이어도 이만큼 쉬었으면 새 문단
    private static let pause = 8.0

    /// - Parameter name: 이름이 같으면 한 사람으로 본다(둘로 갈린 사람에게 같은 이름을 붙였을 때).
    public static func list(_ segments: [Segment], name: (Speaker) -> String? = { $0.rawValue }) -> [Paragraph] {
        var result: [Paragraph] = []
        var index = segments.startIndex
        while index < segments.endIndex {
            let segment = segments[index]
            if var last = result.last {
                let owner = name(last.speaker)
                if name(segment.speaker) == owner {
                    if last.accepts(segment) {
                        last.segments.append(segment)
                        result[result.count - 1] = last
                        index += 1
                        continue
                    }
                } else if !last.asks {
                    // 맞장구 뒤에 하던 말이 이어질 때만 앞 문단에 붙인다
                    let asides = segments[index...].prefix { name($0.speaker) != owner && Backchannel.matches($0.text) }
                    if !asides.isEmpty, let next = segments[asides.endIndex...].first, name(next.speaker) == owner, last.accepts(next) {
                        last.asides += asides
                        result[result.count - 1] = last
                        index = asides.endIndex
                        continue
                    }
                }
            }
            result.append(Paragraph(segments: [segment]))
            index += 1
        }
        return result
    }

    private var asks: Bool { segments.last?.text.last == "?" }

    private func accepts(_ next: Segment) -> Bool {
        guard let last = segments.last, next.start - last.end <= Self.pause else { return false }
        let count = segments.reduce(0) { $0 + $1.text.count }
        return count < Self.length || (!last.endsSentence && count < Self.limit)
    }
}

/// 남의 말을 끊지 않고 넣는 짧은 대꾸
enum Backchannel {
    private static let words: Set<String> = [
        "네", "넵", "넹", "예", "응", "어", "음", "흠", "아", "오", "와", "그쵸", "그죠", "그렇죠", "그렇지", "그러게요", "그렇군요", "그렇구나", "맞아요", "맞아", "맞습니다", "그럼요",
    ]

    static func matches(_ text: String) -> Bool {
        let parts = text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return !parts.isEmpty && parts.count <= 4 && parts.allSatisfy(words.contains)
    }
}

extension Segment {
    var endsSentence: Bool { text.last.map { ".?!".contains($0) } ?? false }
}

/// 말하다 잠깐 쉬어서 끊긴 문장을 도로 잇는다.
public enum SentenceJoiner {
    /// 회의에서 문장 중간에 쉰 것의 절반 이상이 이 안에 든다
    private static let pause = 4.0
    private static let limit = 220

    /// - Parameter segments: 시간순. 사이에 다른 사람이 맞장구만 넣었으면 잇고, 말을 받았으면 잇지 않는다.
    public static func join(_ segments: [Segment]) -> [Segment] {
        var result: [Segment] = []
        for segment in segments {
            let between = result.reversed().prefix { $0.speaker != segment.speaker }
            if between.allSatisfy({ Backchannel.matches($0.text) }), let index = result.lastIndex(where: { $0.speaker == segment.speaker }) {
                let open = result[index]
                if !open.endsSentence, !Backchannel.matches(open.text), segment.start - open.end <= pause, open.text.count + segment.text.count < limit {
                    result[index].text += " " + segment.text
                    result[index].end = max(open.end, segment.end)
                    continue
                }
            }
            result.append(segment)
        }
        return result
    }
}

/// 녹음하는 동안 보일 글. 아직 바뀔 수 있는 말을 하던 문단 끝에 이어 붙여, 확정될 때 자리가 움직이지 않게 한다.
public struct LiveParagraph: Sendable, Equatable, Identifiable {
    public var paragraph: Paragraph?
    public var speaker: Speaker
    public var draft = ""

    /// 확정되기 전과 후에 같은 줄로 남도록, 새 문단은 곧 받을 번호를 미리 쓴다
    public var id: String

    /// - Parameter segments: 확정된 차례대로. 두 트랙이 확정되는 때가 달라 말한 순서와 어긋날 수 있다.
    public static func list(_ segments: [Segment], drafts: [Speaker: String]) -> [LiveParagraph] {
        let ordered = segments.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        var result = Paragraph.list(SentenceJoiner.join(ordered)).map { LiveParagraph(paragraph: $0, speaker: $0.speaker, id: "\($0.id)") }
        var next = segments.count + 1
        for speaker in [Speaker.other, .me] {
            guard let draft = drafts[speaker], !draft.isEmpty else { continue }
            if let index = result.indices.suffix(2).last(where: { result[$0].speaker == speaker }), index == result.indices.last || !(result[index].paragraph?.segments.last?.endsSentence ?? true) {
                result[index].draft = draft
            } else {
                result.append(LiveParagraph(speaker: speaker, draft: draft, id: "\(next)"))
                next += 1
            }
        }
        return result
    }
}
