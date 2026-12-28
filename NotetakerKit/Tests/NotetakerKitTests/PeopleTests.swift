import Foundation
import Testing
@testable import NotetakerKit

struct PeopleTests {
    private let transcript = [
        Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "시작하겠습니다."),
        Segment(id: 2, speaker: .person(2), start: 1, end: 2, text: "좋읍니다.", raw: "조읍니다."),
        Segment(id: 3, speaker: .person(1), start: 2, end: 3, text: "끝."),
    ]

    @Test func 한_마디만_다른_사람으로_바꾼다() {
        let new = TranscriptEditor.newPerson(in: transcript)
        #expect(new == .person(3))
        let edited = TranscriptEditor.setSpeaker(new, of: [3], in: transcript)
        #expect(edited.map(\.speaker) == [.person(1), .person(2), .person(3)])
        #expect(TranscriptEditor.speakers(in: edited) == [.person(1), .person(2), .person(3)])
        #expect(TranscriptEditor.newPerson(in: [Segment(id: 1, speaker: .me, start: 0, end: 1, text: "혼자")]) == .person(1))
    }

    @Test func 글을_고쳐도_처음_받아쓴_글이_남고_빈_글은_무시한다() {
        let edited = TranscriptEditor.setText(" 좋습니다. ", of: 2, in: TranscriptEditor.setText("시작할게요.", of: 1, in: transcript))
        #expect(edited.map(\.text) == ["시작할게요.", "좋습니다.", "끝."])
        #expect(edited.map(\.raw) == ["시작하겠습니다.", "조읍니다.", nil])
        #expect(TranscriptEditor.setText("  ", of: 1, in: transcript) == transcript)
    }

    @Test func 정한_인원수를_저장하고_없는_예전_파일도_읽는다() throws {
        var meeting = Meeting(title: "회의")
        meeting.people = 3
        let data = try JSONEncoder().encode(meeting)
        #expect(try JSONDecoder().decode(Meeting.self, from: data).people == 3)
        var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["people"] = nil
        #expect(try JSONDecoder().decode(Meeting.self, from: JSONSerialization.data(withJSONObject: old)).people == nil)
    }

    @Test func 자주_쓰는_이름만_모은다() {
        var names = SpeakerNames()
        names.set("민석", for: .person(1))
        names.set("나", for: .person(2))
        #expect(names.custom == ["민석"])
    }
}
