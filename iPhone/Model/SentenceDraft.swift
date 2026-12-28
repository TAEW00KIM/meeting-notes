import NotetakerKit

/// 고치는 중인 문장 하나
struct SentenceDraft: Identifiable, Equatable {
    let id: Int
    var speaker: Speaker
    var text: String
    /// 처음 받아쓴 글. 고친 적이 없으면 nil
    let raw: String?

    init(_ segment: Segment) {
        id = segment.id
        speaker = segment.speaker
        text = segment.text
        raw = segment.raw
    }
}
