import FluidAudio
import Foundation
import Testing
@testable import NotetakerKit

/// 시끄러운 곳에서 건너뛴 말을 찾아 다시 묻고, 짧은 대화에서 두 사람을 가른다.
struct NoisyPlaceTests {
    private func levels(_ parts: [(seconds: Double, level: Double)]) -> [Double] {
        parts.flatMap { Array(repeating: $0.level, count: Int(($0.seconds / SpeechRegions.step).rounded())) }
    }

    private func words(_ text: String, from start: Double, each: Double) -> [TimedWord] {
        text.split(separator: " ").enumerated().map { TimedWord(" " + $1, start: start + Double($0) * each, end: start + Double($0 + 1) * each, speaker: .me) }
    }

    @Test func 저음은_자르고_말소리는_그대로_둔다() {
        func gain(_ hertz: Double) -> Double {
            var filter = LowCut(), sum = 0.0, before = 0.0
            for index in 0..<16_000 {
                let x = sin(2 * .pi * hertz * Double(index) / 16_000), y = filter.next(x)
                if index > 4000 { sum += y * y; before += x * x }
            }
            return 10 * log10(sum / before)
        }
        #expect(gain(40) < -25 && abs(gain(90) + 3) < 0.5 && abs(gain(200)) < 0.3 && abs(gain(1000)) < 0.05)
    }

    @Test func 말소리가_있는데_낱말이_없는_자리만_다시_묻는다() {
        let levels = levels([(5, -30), (5, -36), (5, -30), (30, -80), (3, -30)]), audio = VoicedAudio(levels: levels)
        // 5초에서 10초까지의 작은 말이 빠졌다. 긴 침묵은 묻지 않는다
        let heard = words("하나 둘 셋 넷 다섯 여섯 일곱 여덟 아홉 열", from: 0, each: 0.5) + words("하나 둘 셋 넷 다섯 여섯 일곱 여덟 아홉 열", from: 10, each: 0.5) + words("네 좋습니다 그럼 끝", from: 45, each: 0.7)
        let skipped = SkippedSpeech.find(in: audio, heard, levels)
        #expect(skipped.pieces.count == 1)
        #expect(abs(skipped.pieces[0].original.lowerBound - 5.3) < 0.2 && abs(skipped.pieces[0].original.upperBound - 9.8) < 0.2)
        #expect(SkippedSpeech.find(in: audio, heard + words("그 말은 제가 하겠습니다 네 네", from: 5, each: 0.7), levels).pieces.isEmpty)
    }

    @Test func 시각을_늘여_메운_자리도_찾고_글자가_많은_쪽을_쓴다() {
        let levels = levels([(30, -30)]), audio = VoicedAudio(levels: levels)
        let good = words("배포는 다음 주에 하기로 했습니다 다들 확인해 주세요", from: 0, each: 0.6), stretched = words("서류는 한 번에 창구로 제출할 때", from: 5, each: 4)
        #expect(SkippedSpeech.stretched(good).isEmpty && SkippedSpeech.stretched(good + stretched).count == stretched.count)
        // 말을 한두 번 끈 것은 그대로 둔다
        #expect(SkippedSpeech.stretched(words("음 그러니까", from: 0, each: 2.8)).isEmpty)
        let asked = SkippedSpeech.find(in: audio, good + stretched, levels)
        #expect(asked.voiced > 23)
        let fuller = words("서류는 창구로 제출할 때 한 번에 양식을 모두 챙겨 올 수 있는 분이 많지 않습니다", from: 6, each: 0.5)
        let merged = SkippedSpeech.merge(good + stretched, fuller, asked: asked)
        #expect(merged.map(\.text) == (good + fuller).map(\.text))
        #expect(SkippedSpeech.merge(good + stretched, words("서류는", from: 6, each: 0.5), asked: asked) == good + stretched)
    }

    /// 0.3초 말하고 0.2초 쉬기를 되풀이하는 말소리 위에 소음을 깐다(dBFS)
    private func alerts(speech: Double, noise: Double, seconds: Int) -> [Int] {
        var hint = NoiseHint(), random = SystemRandomNumberGenerator(), said: [Int] = []
        let loud = pow(10, speech / 20) * 32768 * 2.0.squareRoot(), rough = pow(10, noise / 20) * 32768 * 3.0.squareRoot()
        for second in 0..<seconds {
            let samples = (0..<16_000).map { index in Int16(clamping: Int((index % 8000 < 4800 ? loud * sin(Double(index) * 0.2) : 0) + rough * Double.random(in: -1...1, using: &random))) }
            if hint.feed(samples) { said.append(second) }
        }
        return said
    }

    @Test func 시끄러운_곳이_이어질_때만_한_번_알린다() {
        #expect(alerts(speech: -30, noise: -36, seconds: 120).count == 1)
        #expect(alerts(speech: -30, noise: -60, seconds: 90).isEmpty)
        // 아무도 말하지 않는 조용한 방, 잠깐 시끄러운 것
        #expect(alerts(speech: -90, noise: -62, seconds: 90).isEmpty)
        #expect(alerts(speech: -30, noise: -36, seconds: 38).isEmpty)
    }

    private func result(_ distance: Float, _ seconds: (Float, Float)) -> DiarizationResult {
        let voices: [String: [Float]] = ["S1": [1, 0], "S2": [1 - distance, (1 - (1 - distance) * (1 - distance)).squareRoot()]]
        let segments = [("S1", Float(0), seconds.0), ("S2", seconds.0, seconds.0 + seconds.1)].map { TimedSpeakerSegment(speakerId: $0.0, embedding: voices[$0.0]!, startTimeSeconds: $0.1, endTimeSeconds: $0.2, qualityScore: 1) }
        return DiarizationResult(segments: segments, speakerDatabase: voices)
    }

    @Test func 목소리가_충분히_다르고_둘_다_웬만큼_말했을_때만_두_사람으로_본다() {
        #expect(VoiceMerger.areDistinct(result(0.447, (15.6, 6.4))))
        #expect(!VoiceMerger.areDistinct(result(0.36, (20, 7))))
        #expect(!VoiceMerger.areDistinct(result(0.8, (20, 2.5))))
    }
}
