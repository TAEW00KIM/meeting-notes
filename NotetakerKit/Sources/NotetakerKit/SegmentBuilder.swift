import Foundation

/// 받아쓴 낱말들을 문장 단위 마디로 묶는다. 말하는 사람이 바뀌면 문장이 끝나지 않아도 나눈다.
public struct SegmentBuilder {
    var maxLength = 140
    var maxPause = 1.2
    /// 이보다 짧은 문장은 다음 문장과 묶는다("네." 하나로 줄이 나뉘지 않게)
    var minLength = 20
    private(set) var segments: [Segment] = []
    private var text = ""
    private var start = 0.0
    private var end = 0.0
    private var speaker = Speaker.unknown

    public static func segments(_ words: [TimedWord]) -> [Segment] {
        var builder = SegmentBuilder()
        words.forEach { builder.append($0) }
        return builder.finish()
    }

    mutating func append(_ word: TimedWord) {
        if !text.isEmpty, word.speaker != speaker || word.start - end > maxPause || text.count > maxLength { flush() }
        if text.isEmpty {
            start = word.start
            speaker = word.speaker
        }
        text += word.text
        end = max(end, word.end)
        if word.endsSentence, text.count >= minLength { flush() }
    }

    mutating func finish() -> [Segment] {
        flush()
        return segments
    }

    private mutating func flush() {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.contains(where: { $0.isLetter || $0.isNumber }) {
            segments.append(Segment(speaker: speaker, start: start, end: max(start, end), text: clean))
        }
        text = ""
        end = 0
    }
}
