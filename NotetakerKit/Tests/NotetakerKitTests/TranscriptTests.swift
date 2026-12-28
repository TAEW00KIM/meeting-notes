import Testing
@testable import NotetakerKit

struct TranscriptTests {
    private func words(_ items: [(String, Double, Double)], _ speaker: Speaker = .me) -> [TimedWord] {
        items.map { TimedWord($0.0, start: $0.1, end: $0.2, speaker: speaker) }
    }

    @Test func 문장이_끝나거나_오래_쉬면_마디를_나눈다() {
        let segments = SegmentBuilder.segments(words([
            ("안녕하세요.", 0, 0.5), (" 이제 회의를 시작하겠습니다.", 0.5, 1), (" 오늘은", 1.2, 1.6), (" 13.부터", 1.6, 2), (" 봅니다", 2, 2.5), (" 다음은", 5, 5.5),
        ]))
        #expect(segments.map(\.text) == ["안녕하세요. 이제 회의를 시작하겠습니다.", "오늘은 13.부터 봅니다", "다음은"])
        #expect(segments.last?.start == 5)
    }

    @Test func 말이_없는_결과는_버린다() {
        #expect(SegmentBuilder.segments(words([(" . ", 0, 1)])).isEmpty)
    }

    @Test func 두_트랙을_시간순으로_섞고_번호를_매긴다() {
        let me = [Segment(speaker: .me, start: 5, end: 6, text: "레디스요")]
        let other = [Segment(speaker: .other, start: 1, end: 2, text: "시작할까요"), Segment(speaker: .other, start: 8, end: 9, text: "네")]
        let result = TranscriptAssembler.assemble([me, other], glossary: Glossary(text: "Redis = 레디스"))
        #expect(result.map(\.id) == [1, 2, 3])
        #expect(result.map(\.speaker) == [.other, .me, .other])
        #expect(result[1].text == "Redis요")
        #expect(result[1].raw == "레디스요")
    }

    @Test func 스피커에서_새어_든_상대_말만_뺀다() {
        let other = [Segment(speaker: .other, start: 10, end: 14, text: "쿼리를 고치고 캐시를 앞에 두겠습니다.")]
        let echo = Segment(speaker: .me, start: 10.4, end: 14.3, text: "쿼리를 고치고 캐시를 앞에 두겠습니다")
        let later = Segment(speaker: .me, start: 60, end: 64, text: "쿼리를 고치고 캐시를 앞에 두겠습니다")
        let reply = Segment(speaker: .me, start: 12, end: 13, text: "네")
        let result = TranscriptAssembler.assemble([[echo, later, reply], other], glossary: Glossary())
        #expect(result.map(\.start) == [10, 12, 60])
    }

    @Test func 내용이_가장_겹치는_마디를_대표로_고른다() {
        let segments = [
            Segment(id: 1, speaker: .me, start: 0, end: 1, text: "배포 일정을 정리하겠습니다"),
            Segment(id: 2, speaker: .me, start: 9, end: 10, text: "그럼 1월 13일 수요일 오전 10시로 확정하겠습니다"),
        ]
        #expect(TranscriptAssembler.closest(to: "배포 일정을 1월 13일 수요일 오전 10시로 확정함", among: segments)?.id == 2)
        #expect(TranscriptAssembler.closest(to: "x", among: []) == nil)
    }

    @Test func 시각을_읽기_쉽게_적는다() {
        #expect(Timecode.string(75.9) == "1:15")
        #expect(Timecode.string(3675) == "1:01:15")
    }
}
