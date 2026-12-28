import Foundation
import Testing
@testable import NotetakerKit

struct SpeakerTests {
    private func words(_ text: String, from start: Double = 0, step: Double = 0.5) -> [TimedWord] {
        text.split(separator: " ").enumerated().map { TimedWord(" " + $1, start: start + Double($0) * step, end: start + Double($0 + 1) * step, speaker: .me) }
    }

    @Test func 사람이_바뀌면_문장이_안_끝나도_마디를_나눈다() {
        // 마침표 없이 주고받는 짧은 말
        let assigned = SpeakerAssigner.assign(words("준비 됐나 응 다 됐어"), turns: [.init(speaker: 7, start: 0, end: 1), .init(speaker: 3, start: 1, end: 2.5)])
        let segments = SegmentBuilder.segments(assigned)
        #expect(segments.map(\.text) == ["준비 됐나", "응 다 됐어"])
        #expect(segments.map(\.speaker) == [.person(1), .person(2)])
    }

    @Test func 혼자_말하면_그대로_나로_둔다() {
        let assigned = SpeakerAssigner.assign(words("혼자 말하는 메모"), turns: [.init(speaker: 1, start: 0, end: 1), .init(speaker: 1, start: 1.2, end: 2)])
        #expect(assigned.allSatisfy { $0.speaker == .me })
        #expect(SpeakerAssigner.assign(words("소리 없음"), turns: []).allSatisfy { $0.speaker == .me })
    }

    @Test func 한_낱말_어긋난_경계는_문장_끝으로_옮긴다() {
        // "네,"는 뒷사람 말인데 소리 경계가 늦게 잡혔다
        let late = SpeakerAssigner.assign(words("어떨까요? 네, 좋습니다."), turns: [.init(speaker: 1, start: 0, end: 1), .init(speaker: 2, start: 1, end: 1.5)])
        #expect(late.map(\.speaker) == [.person(1), .person(2), .person(2)])
        // "정하죠."는 앞사람 말인데 경계가 일찍 잡혔다
        let early = SpeakerAssigner.assign(words("그렇게 정하죠. 네, 좋습니다."), turns: [.init(speaker: 1, start: 0, end: 0.5), .init(speaker: 2, start: 0.5, end: 2)])
        #expect(early.map(\.speaker) == [.person(1), .person(1), .person(2), .person(2)])
    }

    @Test func 화상_상대_말이_새어_들어_갈린_사람은_빼고_센다() {
        let remote = Segment(speaker: .other, start: 5, end: 8, text: "쿼리를 고치고 캐시를 앞에 두겠습니다.")
        let echo = Segment(speaker: .person(2), start: 5.2, end: 8.2, text: "쿼리를 고치고 캐시를 앞에 두겠습니다")
        let mine = Segment(speaker: .person(1), start: 0, end: 2, text: "시작하겠습니다")
        let result = TranscriptAssembler.assemble([[mine, echo], [remote]], glossary: Glossary())
        #expect(result.map(\.speaker) == [.me, .other])
    }

    @Test func 저장한_이름을_그대로_읽고_예전_파일도_읽는다() throws {
        var meeting = Meeting(title: "회의")
        meeting.names.set("정하린", for: .person(1))
        meeting.names.set("나", for: .person(2))
        let copy = try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(meeting))
        #expect(copy == meeting)
        #expect(copy.names.label(.person(1)) == "정하린" && copy.names.label(.person(2)) == "나" && copy.names.label(.person(3)) == "화자 3")
        meeting.names.set(" ", for: .person(1))
        #expect(meeting.names.label(.person(1)) == "화자 1")

        let old = #"{"id":"8F0C2B1E-4C62-4B0E-9B8C-1B1C9A2D3E4F","title":"옛 회의","titleIsCustom":false,"startedAt":0,"duration":1,"status":"ready","wantsSummary":true}"#
        #expect(try JSONDecoder().decode(Meeting.self, from: Data(old.utf8)).names.label(.me) == "나")
        #expect(try JSONDecoder().decode(Speaker.self, from: Data(#""person12""#.utf8)) == .person(12))
    }

    @Test(arguments: [
        ("화자 1이 맡음", "정하린이 맡음"), ("화자 1은 반대함", "정하린은 반대함"), ("화자 12가 맡음", "화자 12가 맡음"), ("화자 1", "정하린"), ("화자 1이어서", "정하린이어서"),
    ])
    func 정리에_쓴_이름도_바꾼다(before: String, after: String) {
        let summary = MeetingSummary(title: "", overview: [.init(text: before, sources: [1])], decisions: [], actions: [.init(text: "일", owner: "화자 1", sources: [1])], topics: [], model: "")
        let result = SpeakerRenamer.rename(summary, from: "화자 1", to: "정하린")
        #expect(result.overview[0].text == after)
        #expect(result.actions[0].owner == "정하린")
    }

    @Test func 받침에_맞춰_조사를_고치고_나는_글에서_안_바꾼다() {
        let summary = MeetingSummary(title: "", overview: [.init(text: "화자 2가 화자 1과 함께", sources: [1])], decisions: [], actions: [.init(text: "하나 더", owner: "나", sources: [1])], topics: [], model: "")
        #expect(SpeakerRenamer.rename(summary, from: "화자 2", to: "오민석").overview[0].text == "오민석이 화자 1과 함께")
        #expect(SpeakerRenamer.rename(summary, from: "화자 1", to: "지아").overview[0].text == "화자 2가 지아와 함께")
        let renamed = SpeakerRenamer.rename(summary, from: "나", to: "정하린").actions[0]
        #expect(renamed.text == "하나 더" && renamed.owner == "정하린")
    }

    @Test func 담당은_이_회의에_있는_화자만_쓴다() {
        var names = SpeakerNames()
        names.set("정하린", for: .person(1))
        let request = SummaryRequest(
            transcript: [Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "제가 할게요"), Segment(id: 2, speaker: .person(2), start: 1, end: 2, text: "저도요")],
            memo: "", glossary: Glossary(), date: .now, names: names
        )
        #expect(Prompt.meeting(request).contains("[1] 0:00 정하린: 제가"))
        let owners = ["정하린", "화자 2", "화자 3", "나", "화자 1"]
        let summary = MeetingSummary(title: "", overview: [], decisions: [], actions: owners.map { .init(text: "일", owner: $0, sources: [1]) }, topics: [], model: "")
        #expect(SummaryChecker.check(summary, against: request).actions.map(\.owner) == ["정하린", "화자 2", nil, nil, nil])
    }

    @Test(arguments: [
        ("일본 주 금요일까지", "이번 주 금요일까지"), ("이본 주까지", "이번 주까지"), ("다움 달 초", "다음 달 초"), ("다음 주 화요일까지", "다음 주 화요일까지"),
        ("마지막 주까지", "마지막 주까지"), ("그다음 주 월요일까지", "그다음 주 월요일까지"), ("다음다음 주 금요일까지", "다음다음 주 금요일까지"), ("저번 주", "저번 주"),
        ("이번주 금요일", "이번주 금요일"), ("늦어도 일본 주 금요일까지", "늦어도 이번 주 금요일까지"), ("두 달 안", "두 달 안"), ("일본 주식", "일본 주식"), ("1월 13일", "1월 13일"),
    ])
    func 기한의_잘못_받아쓴_말을_바로잡는다(heard: String, shown: String) {
        #expect(DueDate.corrected(heard) == shown)
    }

    @Test func 모델이_받아쓴_대로_적어도_기한은_바로잡아_보인다() {
        let request = SummaryRequest(transcript: [Segment(id: 1, speaker: .me, start: 0, end: 1, text: "제가 일본 주 금요일까지 끝내겠습니다")], memo: "", glossary: Glossary(), date: .now)
        for due in ["일본 주 금요일까지", "이번 주 금요일까지"] {
            let summary = MeetingSummary(title: "", overview: [], decisions: [], actions: [.init(text: "일", due: due, sources: [1])], topics: [], model: "")
            #expect(SummaryChecker.check(summary, against: request).actions[0].due == "이번 주 금요일까지")
        }
    }

    @Test func 다시_받아써도_정리의_근거는_같은_시각을_가리킨다() {
        let old = [Segment(id: 1, speaker: .me, start: 0, end: 10, text: "가"), Segment(id: 2, speaker: .me, start: 10, end: 20, text: "나")]
        let new = [Segment(id: 1, speaker: .person(1), start: 0, end: 4, text: "가"), Segment(id: 2, speaker: .person(2), start: 4, end: 10, text: "가"), Segment(id: 3, speaker: .person(1), start: 10, end: 20, text: "나")]
        let summary = MeetingSummary(title: "", overview: [.init(text: "x", sources: [1]), .init(text: "y", sources: [2])], decisions: [], actions: [], topics: [], model: "")
        #expect(SourceMover.move(summary, from: old, to: new).overview.map(\.sources) == [[1, 2], [3]])
    }
}
