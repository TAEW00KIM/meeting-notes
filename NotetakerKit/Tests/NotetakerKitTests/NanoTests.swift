import Foundation
import Testing
@testable import NotetakerKit

struct NanoTests {
    private func levels(_ parts: [(seconds: Double, level: Double)]) -> [Double] {
        parts.flatMap { Array(repeating: $0.level, count: Int($0.seconds / SpeechRegions.step)) }
    }

    @Test func 조용한_곳은_모델에_넣지_않는다() {
        let chunks = SpeechRegions.chunks(levels([(10, -70), (3, -25), (20, -70), (2, -25), (10, -70)]))
        #expect(chunks.count == 2)
        #expect(chunks[0].contains(10) && chunks[0].contains(12.9) && chunks[0].lowerBound > 9 && chunks[0].upperBound < 14)
        #expect(SpeechRegions.chunks(levels([(30, -70)])).isEmpty && SpeechRegions.chunks([]).isEmpty)
    }

    @Test func 딸깍_소리는_말이_아니다() {
        #expect(SpeechRegions.chunks(levels([(5, -80), (0.1, -20), (5, -80)])).isEmpty)
    }

    @Test func 쉬지_않고_말해도_모델이_받는_길이를_넘기지_않고_빠뜨리지_않는다() {
        let chunks = SpeechRegions.chunks(levels([(1, -80), (100, -25), (0.1, -40), (60, -25), (1, -80)]))
        #expect(chunks.allSatisfy { $0.upperBound - $0.lowerBound <= SpeechRegions.longest + 1 })
        #expect(zip(chunks, chunks.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
        #expect(chunks[0].lowerBound < 1 && chunks[chunks.count - 1].upperBound > 161)
    }

    @Test func 시끄러운_방에서는_바닥_소음보다_커야_말로_본다() {
        #expect(SpeechRegions.threshold(levels([(50, -48), (10, -20)])) == -38)
        #expect(SpeechRegions.threshold(levels([(50, -90), (10, -20)])) == -55)
    }

    @Test func 이어_붙인_소리의_시각을_원래_자리로_되돌린다() {
        // 10~13초와 60~62초에만 말이 있다
        let audio = VoicedAudio(levels: levels([(10, -70), (3, -25), (47, -70), (2, -25), (10, -70)]))
        #expect(audio.pieces.count == 2)
        let first = audio.pieces[0], second = audio.pieces[1]
        #expect(first.start == 0 && first.original.contains(11) && second.original.contains(61))
        #expect(abs(second.start - (first.original.upperBound - first.original.lowerBound + VoicedAudio.gap)) < 0.001)
        #expect(abs(audio.original(1) - (first.original.lowerBound + 1)) < 0.001)
        #expect(abs(audio.original(second.start + 1) - (second.original.lowerBound + 1)) < 0.001)
        // 이음매에 걸친 낱말이 50초짜리가 되면 안 된다
        let word = audio.restore(TimedWord(" 네", start: second.start - 0.6, end: second.start + 0.3, speaker: .me))
        #expect(word.start < 14 && word.end < 14 && word.end >= word.start)
    }

    @Test func 낱말에_시각을_차례로_붙인다() {
        let words = NanoTranscriber.words("네, 좋습니다 - 다음은요?", timings: [(0.2, 0.4), (0.5, 1.1), (1.5, 2)], chunk: 10..<13, speaker: .other)
        #expect(words.map(\.text) == [" 네,", " 좋습니다", " -", " 다음은요?"])
        #expect(words.map(\.start) == [10.2, 10.5, 10.5, 11.5])
        // 시각이 모자라도 낱말은 남긴다
        #expect(NanoTranscriber.words("하나 둘", timings: [(1, 2)], chunk: 0..<3, speaker: .me).map(\.start) == [1, 1])
    }

    @Test func 맴도는_말만_줄인다() {
        func words(_ text: String) -> [TimedWord] { text.split(separator: " ").map { TimedWord(" " + $0, start: 0, end: 1, speaker: .me) } }
        func after(_ text: String) -> String { NanoTranscriber.withoutLoops(words(text)).map(\.text).joined().trimmingCharacters(in: .whitespaces) }
        #expect(after("그래서 네 네 네 네 네 네 다음은") == "그래서 네 네 다음은")
        #expect(after("알 수 없는 알 수 없는 알 수 없는 알 수 없는 알 수 없는 끝") == "알 수 없는 알 수 없는 끝")
        #expect(after("네 네 네 좋아요") == "네 네 네 좋아요")
    }

    @Test func 받은_파일은_해시가_맞아야_쓴다() throws {
        let folder = try TemporaryFolder(), url = folder.url.appending(path: "a")
        try Data("hello\n".utf8).write(to: url)
        #expect(NanoModel.File("a", 6, "git:ce013625030ba8dba906f756967f9e9ca394464a").matches(url))
        #expect(NanoModel.File("a", 6, "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03").matches(url))
        #expect(!NanoModel.File("a", 6, "00").matches(url) && !NanoModel.File("a", 7, "git:ce013625030ba8dba906f756967f9e9ca394464a").matches(url))
    }
}
