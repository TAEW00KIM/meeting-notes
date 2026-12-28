import Foundation

/// 받아쓴 낱말마다 누가 말했는지 붙인다.
public enum SpeakerAssigner {
    /// - Parameters:
    ///   - turns: 비어 있거나 한 사람뿐이면 낱말을 그대로 둔다.
    ///   - label: 번호를 말한 쪽으로 바꾼다. 맥에서 나온 소리면 `Speaker.remote`
    public static func assign(_ words: [TimedWord], turns: [SpeakerTurn], as label: (Int) -> Speaker = Speaker.person) -> [TimedWord] {
        let turns = turns.sorted { $0.start < $1.start }
        guard Set(turns.map(\.speaker)).count > 1 else { return words }
        var numbers = words.map { speaker(of: $0, turns) }
        snapToSentences(words, &numbers)
        guard Set(numbers).count > 1 else { return words }
        // 글에 나온 차례대로 화자 1, 2…
        var order: [Int: Int] = [:]
        return zip(words, numbers).map { word, number in
            let position = order[number] ?? order.count + 1
            order[number] = position
            var word = word
            word.speaker = label(position)
            return word
        }
    }

    /// 가장 많이 겹치는 사람. 겹치는 구간이 없으면 가장 가까운 사람
    private static func speaker(of word: TimedWord, _ turns: [SpeakerTurn]) -> Int {
        var overlap: [Int: Double] = [:]
        var nearest = (distance: Double.infinity, speaker: turns[0].speaker)
        for turn in turns {
            let shared = min(turn.end, word.end) - max(turn.start, word.start)
            if shared > 0 { overlap[turn.speaker, default: 0] += shared }
            if -shared < nearest.distance { nearest = (-shared, turn.speaker) }
        }
        return overlap.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key ?? nearest.speaker
    }

    /// 사람이 바뀌는 자리가 문장 끝에서 한 낱말 어긋났으면 문장 끝으로 옮긴다.
    /// 소리로 찾은 경계는 0.2초쯤 흔들리는데, 말은 거의 문장이 끝난 뒤에 넘어간다.
    private static func snapToSentences(_ words: [TimedWord], _ numbers: inout [Int]) {
        for index in words.indices.dropFirst() where numbers[index] != numbers[index - 1] && !words[index - 1].endsSentence {
            let before = numbers[index - 1], after = numbers[index]
            if index >= 2, words[index - 2].endsSentence, numbers[index - 2] == before {
                numbers[index - 1] = after
            } else if words[index].endsSentence, index + 1 < words.count, numbers[index + 1] == after {
                numbers[index] = before
            }
        }
    }
}
