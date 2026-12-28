import Foundation

/// 받아쓴 글을 한 마디씩 손으로 고친다.
public enum TranscriptEditor {
    /// 이 회의에 나온 사람. 말한 차례대로
    public static func speakers(in transcript: [Segment]) -> [Speaker] {
        var seen: Set<Speaker> = []
        return transcript.map(\.speaker).filter { seen.insert($0).inserted }
    }

    /// 아직 없는 사람의 번호. 맥에서 나온 말이면 새 상대로 센다("화상 상대"가 있으면 그다음인 상대 2부터).
    public static func newPerson(in transcript: [Segment], isRemote: Bool = false) -> Speaker {
        let numbers = transcript.compactMap { segment -> Int? in
            switch segment.speaker {
            case .person(let number): isRemote ? nil : number
            case .remote(let number): isRemote ? number : nil
            case .other: isRemote ? 1 : nil
            case .me, .unknown: nil
            }
        }
        let next = (numbers.max() ?? 0) + 1
        return isRemote ? .remote(next) : .person(next)
    }

    public static func setSpeaker(_ speaker: Speaker, of ids: Set<Int>, in transcript: [Segment]) -> [Segment] {
        transcript.map { segment in
            var segment = segment
            if ids.contains(segment.id) { segment.speaker = speaker }
            return segment
        }
    }

    /// 처음 받아쓴 글은 `raw`에 남긴다. 빈 글로는 고치지 않는다.
    public static func setText(_ text: String, of id: Int, in transcript: [Segment]) -> [Segment] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return transcript }
        return transcript.map { segment in
            guard segment.id == id, segment.text != text else { return segment }
            var segment = segment
            segment.raw = segment.raw ?? segment.text
            segment.text = text
            return segment
        }
    }
}
