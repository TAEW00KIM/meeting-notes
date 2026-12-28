import Testing
@testable import NotetakerKit

/// 말하다 잠깐 쉴 때마다 줄이 끊기면 회의 하나가 잘게 나뉜다.
struct ParagraphTests {
    private func line(_ id: Int, _ speaker: Speaker, _ start: Double, _ end: Double, _ text: String) -> Segment { Segment(id: id, speaker: speaker, start: start, end: end, text: text) }

    @Test func 말하다_쉰_문장을_잇는다() {
        let joined = SentenceJoiner.join([line(0, .me, 0, 2, "예약 화면은"), line(0, .me, 4, 6, "지난주에 끝났습니다."), line(0, .me, 8, 9, "다음은")])
        #expect(joined.map(\.text) == ["예약 화면은 지난주에 끝났습니다.", "다음은"])
        #expect(joined[0].end == 6)
    }

    @Test func 맞장구가_끼어도_잇고_말을_받으면_잇지_않는다() {
        let before = line(0, .remote(1), 0, 2, "예약 화면은"), after = line(0, .remote(1), 3.5, 5, "지난주에 끝났습니다.")
        #expect(SentenceJoiner.join([before, line(0, .me, 2, 2.3, "네, 네."), after]).map(\.text) == ["예약 화면은 지난주에 끝났습니다.", "네, 네."])
        #expect(SentenceJoiner.join([before, line(0, .me, 2, 3, "잠깐만요."), after]).count == 3)
    }

    @Test func 오래_쉬었거나_너무_길면_잇지_않는다() {
        #expect(SentenceJoiner.join([line(0, .me, 0, 2, "그래서"), line(0, .me, 9, 10, "끝")]).count == 2)
        let long = String(repeating: "가", count: 150)
        #expect(SentenceJoiner.join([line(0, .me, 0, 2, long), line(0, .me, 3, 4, long)]).count == 2)
    }

    @Test func 이어_말한_것은_한_문단이고_맞장구는_곁에_둔다() {
        let list = Paragraph.list([
            line(1, .remote(1), 0, 2, "먼저 말씀드릴게요."), line(2, .me, 2, 2.4, "네."), line(3, .remote(1), 2.5, 5, "다 끝났습니다."), line(4, .me, 5, 6, "고생하셨어요."),
        ])
        #expect(list.map(\.text) == ["먼저 말씀드릴게요. 다 끝났습니다.", "고생하셨어요."])
        #expect(list[0].asides.map(\.id) == [2])
        #expect(list.map(\.id) == [1, 4])
    }

    @Test func 물음에_한_대답은_맞장구가_아니다() {
        let list = Paragraph.list([line(1, .remote(1), 0, 2, "금요일까지 될까요?"), line(2, .me, 2, 2.4, "네."), line(3, .remote(1), 2.5, 5, "감사합니다.")])
        #expect(list.map(\.text) == ["금요일까지 될까요?", "네.", "감사합니다."])
    }

    @Test func 모든_문장이_한_번씩만_나온다() {
        let speakers: [Speaker] = [.me, .remote(1), .remote(1), .me, .remote(2), .remote(1), .remote(1), .me]
        let lines = (0..<200).map { line($0 + 1, speakers[$0 * 7 % 8], Double($0) * 2, Double($0) * 2 + 1.5, $0 % 3 == 0 ? "네." : "문장 \($0)입니다.") }
        let list = Paragraph.list(lines)
        #expect(list.flatMap { $0.segments + $0.asides }.map(\.id).sorted() == Array(1...200))
        #expect(list.allSatisfy { $0.text.count < 700 })
    }

    @Test func 길어지면_문장_끝에서_문단을_바꾼다() {
        let sentence = String(repeating: "가", count: 99) + "."
        let list = Paragraph.list((0..<6).map { line($0 + 1, .me, Double($0), Double($0) + 1, sentence) })
        #expect(list.map(\.segments.count) == [3, 3])
    }

    @Test func 같은_이름을_붙인_두_사람은_한_문단이_된다() {
        var names = SpeakerNames()
        names.set("민석", for: .remote(1))
        names.set("민석", for: .remote(3))
        let lines = [line(1, .remote(1), 0, 1, "하나."), line(2, .remote(3), 1, 2, "둘.")]
        #expect(Paragraph.list(lines).count == 2)
        #expect(Paragraph.list(lines, name: names.label).count == 1)
        #expect(Markdown.transcript(lines, names: names) == "0:00 **민석** 하나. 둘.")
    }

    @Test func 늦게_확정된_말도_말한_차례에_놓는다() {
        let lines = [line(1, .me, 6, 7, "언제 끝날까요?"), line(2, .other, 0, 5, "원인을 찾았습니다.")]
        #expect(LiveParagraph.list(lines, drafts: [:]).map(\.id) == ["2", "1"])
    }

    @Test func 녹음_중에는_확정_전_말을_하던_문단에_잇는다() {
        let lines = [line(1, .me, 0, 1, "시작할게요."), line(2, .other, 1, 3, "네, 저는")]
        let list = LiveParagraph.list(lines, drafts: [.other: "알림을 맡았", .me: "좋아"])
        #expect(list.map(\.draft) == ["", "알림을 맡았", "좋아"])
        // 확정되면 받을 번호를 미리 써서 같은 줄로 남는다
        #expect(list[2].id == "3")
        #expect(LiveParagraph.list(lines + [line(3, .me, 3, 4, "좋아요.")], drafts: [:])[2].id == "3")
    }
}
