import Foundation
import Testing
@testable import NotetakerKit

/// 다시 받아쓰면 글과 사람과 번호가 모두 바뀐다. 그래도 남아야 할 것이 남는지 본다.
struct RedoTests {
    let place: TemporaryFolder
    let store: MeetingStore

    init() throws {
        place = try TemporaryFolder()
        store = MeetingStore(root: place.url)
    }

    private struct Ear: SpeechRecognizer {
        let engine = SpeechEngine.apple
        let words: [TimedWord]
        func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) { (words, 20) }
    }

    private struct Answer: SummaryProvider {
        func summarize(_ request: SummaryRequest) async throws -> MeetingSummary {
            let owner = request.names.label(request.transcript[0].speaker)
            return MeetingSummary(title: "", overview: [], decisions: [], actions: [
                .init(text: "주간 보고서 작성하기", owner: owner, sources: [1]), .init(text: "회의실 예약하기", owner: owner, sources: [2]),
            ], topics: [], model: "가짜")
        }
    }

    private func redo(hears words: [TimedWord]) async throws -> (Meeting, MeetingStore.Folder) {
        var meeting = Meeting(title: "회의", status: .ready, people: 1, staysLocal: false)
        meeting.names = SpeakerNames([.person(1): "하린"])
        let folder = try store.create(meeting)
        try Data().write(to: folder.audio.appending(path: "mic.m4a"))
        try store.save([
            Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "인사"), Segment(id: 2, speaker: .person(1), start: 2, end: 5, text: "보고서를 쓰겠습니다."),
            Segment(id: 3, speaker: .person(2), start: 12, end: 15, text: "회의실을 잡겠습니다."),
        ], in: folder)
        try store.save(MeetingSummary(title: "", overview: [], decisions: [], actions: [
            .init(text: "주간 보고서 작성", owner: "하린", sources: [2], isDone: true), .init(text: "회의실 예약", owner: "화자 2", sources: [3]),
        ], topics: [], model: "가짜"), in: folder)
        let done = await MeetingProcessor(store: store, separator: nil, engines: SpeechEngines(local: [Ear(words: words)])).process(meeting, in: folder, provider: Answer(), redo: true)
        return (done, folder)
    }

    @Test func 다시_받아써_번호와_이름이_바뀌어도_끝낸_일의_표시가_남는다() async throws {
        let (meeting, folder) = try await redo(hears: [TimedWord(" 보고서를 쓰겠습니다.", start: 2, end: 5, speaker: .me), TimedWord(" 회의실을 잡겠습니다.", start: 12, end: 15, speaker: .me)])
        #expect(meeting.names.custom.isEmpty && store.transcript(in: folder).count == 2)
        let actions = store.summary(in: folder)?.actions ?? []
        #expect(actions.map(\.text) == ["주간 보고서 작성하기", "회의실 예약하기"] && actions.map(\.isDone) == [true, false])
    }

    @Test func 다시_받아쓴_글이_비면_전의_글과_정리를_그대로_둔다() async throws {
        let (meeting, folder) = try await redo(hears: [])
        #expect(meeting.status == .ready && meeting.problem != nil)
        #expect(store.transcript(in: folder).map(\.text) == ["인사", "보고서를 쓰겠습니다.", "회의실을 잡겠습니다."])
        #expect(store.summary(in: folder)?.actions.first?.sources == [2] && meeting.names.custom == ["하린"])
    }
}
