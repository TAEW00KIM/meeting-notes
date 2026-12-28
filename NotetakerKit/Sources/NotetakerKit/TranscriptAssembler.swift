import Foundation

public enum TranscriptAssembler {
    /// 트랙별 마디를 시간순으로 섞고, 스피커에서 새어 들어온 말을 빼고, 쉬느라 끊긴 문장을 잇고, 용어를 바로잡고, 번호를 1부터 매긴다.
    public static func assemble(_ tracks: [[Segment]], glossary: Glossary) -> [Segment] { assemble(tracks, glossary: glossary, owner: nil).0 }

    /// - Parameter owner: 목소리로 찾은 나
    /// - Returns: 번호를 다시 매긴 글과, 그 글에서의 나. 다른 사람이 나로 적히지 않게 번호를 함께 옮긴다
    static func assemble(_ tracks: [[Segment]], glossary: Glossary, owner: Speaker?) -> ([Segment], Speaker?) {
        let corrector = GlossaryCorrector(glossary)
        let all = tracks.flatMap { $0 }
        let others = all.filter(\.speaker.isRemote)
        let kept = all.filter { $0.speaker.isRemote || !isEcho($0, of: others) }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        let numbers = numbers(kept)
        let segments = SentenceJoiner.join(kept.map { segment in
            var segment = segment
            segment.speaker = numbers[segment.speaker] ?? segment.speaker
            return segment
        })
            .enumerated().map { index, segment in
                var segment = segment
                segment.id = index + 1
                let corrected = corrector.correct(segment.text).text
                if corrected != segment.text {
                    segment.raw = segment.text
                    segment.text = corrected
                }
                return segment
            }
        return (segments, owner.flatMap { numbers[$0] })
    }

    /// 새어 든 말을 빼고 나면 번호가 비거나 한 사람만 남을 수 있다. 마이크 쪽과 상대 쪽을 따로,
    /// 한 사람이면 "나"나 "화상 상대"로, 아니면 말한 차례대로 다시 매긴다.
    private static func numbers(_ segments: [Segment]) -> [Speaker: Speaker] {
        var people: [Speaker] = [], remotes: [Speaker] = []
        for speaker in segments.map(\.speaker) {
            if case .person = speaker, !people.contains(speaker) { people.append(speaker) }
            if case .remote = speaker, !remotes.contains(speaker) { remotes.append(speaker) }
        }
        let mine = people.enumerated().map { ($0.element, people.count == 1 ? Speaker.me : .person($0.offset + 1)) }
        let theirs = remotes.enumerated().map { ($0.element, remotes.count == 1 ? Speaker.other : .remote($0.offset + 1)) }
        return Dictionary(uniqueKeysWithValues: mine + theirs)
    }

    /// 스피커로 회의를 들으면 상대 말이 마이크에도 잡힌다. 같은 때 거의 같은 글이면 새어 들어온 것으로 본다.
    static func isEcho(_ segment: Segment, of others: [Segment]) -> Bool {
        let mine = pairs(segment.text)
        guard mine.count >= 5 else { return false }
        let nearby = others.filter { $0.end > segment.start - 1 && $0.start < segment.end + 1 }.map(\.text).joined(separator: " ")
        let theirs = pairs(nearby)
        return Double(mine.intersection(theirs).count) / Double(mine.count) >= 0.7
    }

    /// 글이 가장 많이 겹치는 마디. 요약 한 줄에 근거가 여러 개일 때 대표를 고른다.
    public static func closest(to text: String, among segments: [Segment]) -> Segment? {
        let wanted = pairs(text)
        return segments.max { wanted.intersection(pairs($0.text)).count < wanted.intersection(pairs($1.text)).count }
    }

    private static func pairs(_ text: String) -> Set<String> {
        let letters = Array(text.filter { $0.isLetter || $0.isNumber })
        return letters.count < 2 ? [] : Set((1..<letters.count).map { String(letters[($0 - 1)...$0]) })
    }
}
