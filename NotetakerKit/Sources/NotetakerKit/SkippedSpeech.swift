import Foundation

/// 시끄러운 녹음에서 Gemini가 건너뛴 말을 찾고, 다시 받아쓴 것을 끼워 넣는다.
///
/// 멀리 앉은 사람의 작은 말은 배경으로 보고 통째로 빼는 일이 있다. 그 자리만 따로 보내면 들린다.
/// 뺀 자리는 비어 있기도 하고, 앞뒤 낱말의 시각을 길게 늘여 메워져 있기도 하다.
enum SkippedSpeech {
    /// 시각이 말로는 나올 수 없게 늘어진 낱말들. 하나씩은 말을 끄는 것일 수 있어 셋 넘게 모인 것만 본다.
    static func stretched(_ words: [TimedWord]) -> Set<Int> {
        let slow = words.indices.filter { words[$0].end - words[$0].start > 0.6 + 0.35 * Double(letters([words[$0]])) }
        var runs: [ClosedRange<Int>] = [], counts: [Int] = []
        for index in slow {
            // 사이에 낀 짧은 낱말도 시각을 믿을 수 없다
            if let last = runs.last, index - last.upperBound <= 4 { runs[runs.count - 1] = last.lowerBound...index; counts[counts.count - 1] += 1 } else { runs.append(index...index); counts.append(1) }
        }
        return Set(zip(runs, counts).filter { $1 >= 3 }.flatMap { Array($0.0) })
    }

    /// 다시 들어 볼 자리. `audio`는 처음에 보낸 것
    static func find(in audio: VoicedAudio, _ words: [TimedWord], _ levels: [Double]) -> VoicedAudio {
        let doubtful = stretched(words)
        return audio.missed(by: words.indices.filter { !doubtful.contains($0) }.map { words[$0] }, levels)
    }

    /// 자리마다 글자가 많은 쪽을 쓴다. 다시 물은 답이 더 짧으면 처음 것을 남긴다.
    static func merge(_ first: [TimedWord], _ second: [TimedWord], asked: VoicedAudio) -> [TimedWord] {
        var kept = first, added: [TimedWord] = []
        for piece in asked.pieces {
            func isInside(_ word: TimedWord) -> Bool { piece.original.contains((word.start + word.end) / 2) }
            let old = kept.filter(isInside), new = second.filter(isInside)
            guard letters(new) > letters(old) else { continue }
            kept.removeAll(where: isInside)
            added += new
        }
        return (kept + added).sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    private static func letters(_ words: [TimedWord]) -> Int { words.reduce(0) { $0 + $1.text.count { $0.isLetter || $0.isNumber } } }
}
