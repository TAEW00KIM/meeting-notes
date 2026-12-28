import Foundation
import Testing
@testable import NotetakerKit

struct VoiceTests {
    /// (초, 목소리마다의 확률)로 0.01초 칸을 만든다
    private func activity(_ parts: [(seconds: Double, voices: [Int: Float])]) -> VoiceActivity {
        var result = VoiceActivity()
        for part in parts {
            let frame = (0..<VoiceActivity.voices).map { part.voices[$0] ?? 0 }
            for _ in 0..<Int((part.seconds * 100).rounded()) { result.add(frame[...]) }
        }
        return result
    }

    private func isClose(_ turns: [SpeakerTurn], _ expected: [(Int, Double, Double)]) -> Bool {
        turns.count == expected.count && zip(turns, expected).allSatisfy { $0.speaker == $1.0 && abs($0.start - $1.1) < 0.03 && abs($0.end - $1.2) < 0.03 }
    }

    @Test func 먼저_말한_사람부터_번호를_매기고_짧은_대답도_남긴다() {
        let turns = activity([(1, [:]), (3, [4: 0.9]), (0.4, [1: 0.8]), (2, [4: 0.9])]).turns(people: nil)
        #expect(isClose(turns, [(1, 1, 4), (2, 4, 4.4), (1, 4.4, 6.4)]))
    }

    @Test func 겹쳐_말하면_더_또렷한_사람에게_주고_순간의_흔들림은_버린다() {
        let turns = activity([(2, [0: 0.9]), (0.5, [0: 0.6, 1: 0.9]), (2, [1: 0.9]), (0.1, [2: 0.9]), (2, [1: 0.9])]).turns(people: nil)
        #expect(isClose(turns, [(1, 0, 2), (2, 2, 4.5), (2, 4.6, 6.6)]))
    }

    @Test func 긴_회의에서_몇_초만_들린_목소리는_남은_사람에게_준다() {
        let long = activity([(300, [0: 0.9]), (200, [1: 0.9]), (6, [2: 0.8, 1: 0.2]), (30, [0: 0.9])])
        #expect(isClose(long.turns(people: nil), [(1, 0, 300), (2, 300, 506), (1, 506, 536)]))
        // 사람 수를 정해 주었으면 그 수까지는 남긴다
        #expect(Set(long.turns(people: 3).map(\.speaker)).count == 3)
        // 짧은 대화에서는 몇 초만 말해도 사람이다
        #expect(Set(activity([(30, [0: 0.9]), (3, [1: 0.9])]).turns(people: nil).map(\.speaker)).count == 2)
    }

    @Test func 정한_수보다_많이_들리면_많이_말한_사람만_남긴다() {
        let turns = activity([(20, [0: 0.9]), (15, [1: 0.9]), (12, [2: 0.9, 0: 0.3])]).turns(people: 2)
        #expect(isClose(turns, [(1, 0, 20), (2, 20, 35), (1, 35, 47)]))
    }

    @Test func 받아쓴_말이_거의_없는_목소리는_옆자리_사람으로_본다() {
        // 목소리 2는 더 오래 말했지만 받아쓴 낱말이 두 개뿐이다
        let sound = activity([(20, [0: 0.9]), (30, [2: 0.9]), (15, [1: 0.9])])
        let words = stride(from: 0.0, to: 20, by: 0.5).map { $0 } + [30, 40] + stride(from: 50.0, to: 65, by: 0.5)
        let heard = words.map { TimedWord(" 말", start: $0, end: $0 + 0.5, speaker: .me) }
        for people in [nil, 2] {
            let turns = sound.turns(people: people, words: heard)
            #expect(Set(turns.map(\.speaker)) == [1, 2])
            #expect(turns.filter { $0.start >= 20 && $0.end <= 50 }.reduce(0) { $0 + $1.end - $1.start } < 1.2)
        }
        #expect(Set(sound.turns(people: nil).map(\.speaker)).count == 3)
    }

    @Test func 말소리가_없으면_비어_있다() {
        #expect(activity([(5, [0: 0.3])]).turns(people: nil).isEmpty)
        #expect(VoiceActivity().turns(people: 2).isEmpty)
    }

    // MARK: 묶인 두 사람 가르기

    private func voice(_ angle: Double, _ sway: Double) -> [Float] { [Float(cos(angle + sway)), Float(sin(angle + sway)), 0] }

    /// 4초짜리 말이 이어지고, 말마다 목소리 각도가 `angles`를 차례로 돈다
    private func talk(_ angles: [Double], count: Int) -> ([SpeakerTurn], [Int: [Float]]) {
        let pieces = (0..<count).map { SpeakerTurn(speaker: 1, start: Double($0) * 4, end: Double($0) * 4 + 4) }
        return (pieces, Dictionary(uniqueKeysWithValues: (0..<count).map { ($0, voice(angles[$0 % angles.count], $0 % 3 == 0 ? 0.1 : -0.05)) }))
    }

    @Test func 목소리가_두_무리로_뚜렷이_갈리면_나누고_아니면_그대로_둔다() {
        let two = talk([0, 1.2], count: 12), one = talk([0, 0.3], count: 12)
        #expect(Set(VoiceSplitter.groups(two.0, two.1, limit: nil).map(Set.init)) == [Set(stride(from: 0, to: 12, by: 2)), Set(stride(from: 1, to: 12, by: 2))])
        #expect(VoiceSplitter.groups(one.0, one.1, limit: nil).count == 1)
        // 정해 준 사람 수를 넘겨 나누지 않는다
        #expect(VoiceSplitter.groups(two.0, two.1, limit: 1).count == 1)
        // 한쪽이 10초도 말하지 않았으면 잡음으로 본다
        let few = talk([0, 0, 0, 0, 0, 1.2], count: 12)
        #expect(VoiceSplitter.groups(few.0, few.1, limit: nil).count == 1)
    }

    @Test func 긴_말은_4초쯤으로_잘라_본다() {
        #expect(VoiceSplitter.pieces(.init(speaker: 1, start: 10, end: 11)).count == 1)
        let pieces = VoiceSplitter.pieces(.init(speaker: 1, start: 10, end: 22))
        #expect(pieces.map(\.start) == [10, 14, 18] && pieces.last?.end == 22)
    }
}
