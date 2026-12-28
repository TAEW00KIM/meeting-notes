import AVFoundation
import Testing
@testable import NotetakerKit

/// 화상 상대가 여럿일 때. 가르지 않으면 상대가 모두 "화상 상대" 하나로 적힌다.
struct RemoteTests {
    @Test func 상대가_여럿이면_내_쪽과_따로_번호를_매긴다() {
        let mic = [Segment(speaker: .person(2), start: 0, end: 1, text: "시작할게요"), Segment(speaker: .person(1), start: 6, end: 7, text: "좋아요")]
        let mac = [Segment(speaker: .remote(3), start: 2, end: 3, text: "네"), Segment(speaker: .remote(1), start: 4, end: 5, text: "저도요")]
        #expect(TranscriptAssembler.assemble([mic, mac], glossary: Glossary()).map(\.speaker) == [.person(1), .remote(1), .remote(2), .person(2)])
        // 상대가 한 사람뿐이면 번호를 붙이지 않는다
        #expect(TranscriptAssembler.assemble([mic, [mac[0]]], glossary: Glossary()).map(\.speaker) == [.person(1), .other, .person(2)])
    }

    @Test func 나뉜_상대의_말도_새어_들면_뺀다() {
        let remote = Segment(speaker: .remote(2), start: 5, end: 8, text: "쿼리를 고치고 캐시를 앞에 두겠습니다.")
        let first = Segment(speaker: .remote(1), start: 1, end: 2, text: "시작하죠.")
        let echo = Segment(speaker: .me, start: 5.2, end: 8.2, text: "쿼리를 고치고 캐시를 앞에 두겠습니다")
        #expect(TranscriptAssembler.assemble([[echo], [first, remote]], glossary: Glossary()).map(\.speaker) == [.remote(1), .remote(2)])
    }

    @Test func 상대의_이름과_저장() throws {
        #expect(try JSONDecoder().decode(Speaker.self, from: JSONEncoder().encode(Speaker.remote(12))) == .remote(12))
        var names = SpeakerNames()
        #expect(names.label(.remote(2)) == "상대 2")
        names.set("오민석", for: .remote(2))
        #expect(names.label(.remote(2)) == "오민석" && names.label(.person(2)) == "화자 2")
        #expect(SpeakerNames.isPlaceholder("상대 2") && SpeakerNames.isPlaceholder("화상 상대") && !SpeakerNames.isPlaceholder("오민석"))
    }

    @Test func 한_줄을_새_사람으로_바꿀_때_상대는_상대로_센다() {
        let split = [Segment(id: 1, speaker: .me, start: 0, end: 1, text: "가"), Segment(id: 2, speaker: .remote(2), start: 1, end: 2, text: "나")]
        #expect(TranscriptEditor.newPerson(in: split, isRemote: true) == .remote(3))
        #expect(TranscriptEditor.newPerson(in: split) == .person(1))
        #expect(TranscriptEditor.newPerson(in: [Segment(id: 1, speaker: .other, start: 0, end: 1, text: "가")], isRemote: true) == .remote(2))
    }

    @Test func 담당은_이_회의에_있는_상대만_쓴다() {
        let request = SummaryRequest(transcript: [Segment(id: 1, speaker: .remote(1), start: 0, end: 1, text: "제가 상대 회사에 물어볼게요"), Segment(id: 2, speaker: .remote(2), start: 1, end: 2, text: "네")], memo: "", glossary: Glossary(), date: .now)
        #expect(Prompt.meeting(request).contains("[2] 0:01 상대 2: 네"))
        let summary = MeetingSummary(title: "", overview: [], decisions: [], actions: ["상대 1", "상대 3", "화상 상대", "상대"].map { .init(text: "일", owner: $0, sources: [1]) }, topics: [], model: "")
        #expect(SummaryChecker.check(summary, against: request).actions.map(\.owner) == ["상대 1", nil, nil, nil])
    }

    @Test func 상대_인원수를_따로_저장한다() throws {
        let meeting = Meeting(title: "회의", people: 1, remotePeople: 3)
        let copy = try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(meeting))
        #expect(copy.people == 1 && copy.remotePeople == 3)
    }

    @Test func 정한_수가_많아_갈린_한_사람은_도로_합친다() {
        // B는 A와 거의 같은 목소리, C는 다른 목소리
        let voices: [String: [Float]] = ["A": [1, 0, 0.1], "B": [1, 0.3, 0.1], "C": [0.2, 1, 0]]
        #expect(VoiceMerger.merges(voices) == ["B": "A"])
        #expect(VoiceMerger.distance([1, 0], [0, 1]) == 1 && VoiceMerger.distance([], []) == 1)
    }

    /// 0~10초 상대, 10~14초 나, 14~18초 둘이 함께. 새어 든 소리는 상대보다 20dB 작다
    private func filter(leak: Double) throws -> LeakFilter {
        let system = (0..<360).map { $0 < 200 || $0 >= 280 ? -20.0 : -90 }
        let mic = (0..<360).map { $0 < 200 ? leak : -25.0 }
        return try #require(LeakFilter(mic: mic, system: system))
    }

    @Test func 새어_든_말만_빼고_겹쳐_말한_것은_남긴다() throws {
        let words = [2.0, 11, 15].map { TimedWord(" 말", start: $0, end: $0 + 0.5, speaker: .me) }
        #expect(try filter(leak: -40).removeLeaks(from: words).map(\.start) == [11, 15])
        #expect(LeakFilter(mic: [-30, -30], system: [-20, -20]) == nil)
    }

    @Test func 새어_든_목소리로_갈린_사람을_뺀다() throws {
        let turns = [SpeakerTurn(speaker: 1, start: 0, end: 9), SpeakerTurn(speaker: 1, start: 10.5, end: 10.8), SpeakerTurn(speaker: 2, start: 10, end: 14), SpeakerTurn(speaker: 2, start: 14.5, end: 17)]
        #expect(try filter(leak: -40).removeLeaks(from: turns).map(\.speaker) == [2, 2])
    }

    @Test func 그만두면_녹음을_끝까지_읽지_않는다() async throws {
        let read = Task {
            var count = 0
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: VoiceFormat.pcm, frameCapacity: 1600))
            buffer.frameLength = 1600
            await #expect(throws: CancellationError.self) {
                try LeakFilter.levels(lowCut: true) {
                    count += 1
                    if count == 3 { withUnsafeCurrentTask { $0?.cancel() } }
                    return count <= 100 ? buffer : nil
                }
            }
            return count
        }
        #expect(try await read.value == 3)
    }
}
