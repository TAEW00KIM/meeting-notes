import Foundation
import Testing
@testable import NotetakerKit

/// 참석자 이름을 미리 적고, 화자와 맞추고, 다시 받아써도 지키는 일
struct NamesTests {
    let place: TemporaryFolder

    init() throws { place = try TemporaryFolder() }

    // MARK: 참석자

    @Test func 나는_적지_않고_셀_때만_더한다() {
        var people = Attendees()
        #expect(people.people(isRemote: false) == nil && people.people(isRemote: true) == nil)
        people.add(" 하린, 민석\n나,화자 1, 상대 2,하린 ,", isRemote: false)
        people.add("지안, 민석", isRemote: true)
        #expect(people == Attendees(mine: ["하린", "민석"], remote: ["지안"]))
        #expect(people.people(isRemote: false) == 3 && people.people(isRemote: true) == 1)
        people.remove("민석")
        #expect(people.all == ["하린", "지안"])
    }

    @Test func 참석자와_추측을_저장하고_없는_예전_파일도_읽는다() throws {
        var meeting = Meeting(title: "회의")
        let plain = String(decoding: try JSONEncoder().encode(meeting), as: UTF8.self)
        #expect(!plain.contains("attendee") && !plain.contains("Guesses"))
        meeting.attendees = Attendees(mine: ["하린"], remote: ["지안"])
        meeting.guesses = [NameGuess(speaker: .person(1), name: "하린", sources: [3])]
        #expect(try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(meeting)) == meeting)
        let old = try JSONDecoder().decode(Meeting.self, from: Data(plain.utf8))
        #expect(old.attendees.isEmpty && old.guesses.isEmpty)
    }

    @Test func 직접_고른_인원이_이름의_수보다_먼저고_가져온_파일은_세지_않는다() {
        var meeting = Meeting(title: "회의", attendees: Attendees(mine: ["하린"], remote: ["지안", "민석"]))
        #expect(meeting.namedPeople(isRemote: false) == 2 && meeting.namedPeople(isRemote: true) == 2)
        meeting.people = 4
        #expect(meeting.namedPeople(isRemote: false) == nil && meeting.namedPeople(isRemote: true) == 2)
        meeting.importedFrom = "a.m4a"
        #expect(meeting.namedPeople(isRemote: true) == nil)
    }

    // MARK: 추측

    private func line(_ id: Int, _ speaker: Speaker, _ text: String) -> Segment { Segment(id: id, speaker: speaker, start: Double(id), end: Double(id) + 1, text: text) }

    private func request(_ names: SpeakerNames = SpeakerNames(), mine: [String] = ["정하린", "오민석", "지안"]) -> SummaryRequest {
        SummaryRequest(transcript: [
            line(1, .person(1), "안녕하세요. 정하린입니다."), line(2, .person(2), "민석입니다. 시작하죠."), line(3, .person(1), "지안 님, 일정은 어떤가요?"),
            line(4, .person(3), "네, 금요일까지 됩니다."), line(5, .person(2), "좋습니다."),
        ], memo: "", glossary: Glossary(), date: .now, names: names, attendees: Attendees(mine: mine))
    }

    private func checked(_ drafts: [(String, String, [Int])], _ request: SummaryRequest) -> [NameGuess] {
        GuessChecker.check(drafts.map { .init(speaker: $0.0, name: $0.1, sources: $0.2) }, against: request)
    }

    @Test func 근거_줄에_이름이_있는_추측만_남긴다() {
        let right = checked([("화자 1", "정하린", [1]), ("화자 2", "오민석", [2, 5]), ("화자 3", "지안", [3, 4])], request())
        #expect(right == [NameGuess(speaker: .person(1), name: "정하린", sources: [1]), NameGuess(speaker: .person(2), name: "오민석", sources: [2]), NameGuess(speaker: .person(3), name: "지안", sources: [3])])
        // 이름이 없는 줄, 없는 줄, 목록에 없는 이름, 없는 화자
        #expect(checked([("화자 2", "오민석", [5]), ("화자 1", "정하린", [99]), ("화자 3", "서지안", [3]), ("화자 4", "지안", [3]), ("나", "지안", [3])], request()).isEmpty)
    }

    @Test func 한_이름이나_한_화자에_둘이_걸리면_모두_버린다() {
        #expect(checked([("화자 1", "정하린", [1]), ("화자 2", "정하린", [1])], request()).isEmpty)
        #expect(checked([("화자 1", "정하린", [1]), ("화자 1", "지안", [3])], request()).isEmpty)
    }

    @Test func 이미_이름을_붙인_화자와_쓴_이름은_다시_묻지_않는다() {
        let named = SpeakerNames([.person(1): "정하린", .person(2): "나"])
        #expect(checked([("정하린", "지안", [3]), ("화자 3", "정하린", [1]), ("화자 3", "지안", [3])], request(named)) == [NameGuess(speaker: .person(3), name: "지안", sources: [3])])
        var meeting = Meeting(title: "회의", attendees: Attendees(mine: ["하린", "민석"], remote: ["지안"]))
        meeting.guesses = [NameGuess(speaker: .person(1), name: "하린", sources: [1]), NameGuess(speaker: .person(2), name: "민석", sources: [2])]
        meeting.names.set("하린", for: .person(2))
        #expect(meeting.openGuesses.isEmpty)
        #expect(meeting.freeNames(for: .person(1)) == ["민석", "지안"] && meeting.freeNames(for: .remote(1)) == ["지안", "민석"])
    }

    @Test(arguments: [("정하린", "정하린입니다", true), ("정하린", "하린 님이 해 주세요", true), ("정하린", "정아린입니다", true), ("하린", "아린입니다", false), ("정하린", "정한 일은 하기로", false), ("Alex", "네 alex입니다", true), ("오민석", "민수 님", false),
        ("김지수", "페이지 수를 확인하세요", false), ("Al", "Also we need it", false), ("서연 대리", "서연 대리님, 됐나요?", true), ("하림", "하림막을 쳤어요", false), ("지안", "네, 지안 팀장님께", true), ("하린", "하린아 이것 좀", true)])
    func 이름을_부른_줄인지_본다(name: String, text: String, expected: Bool) {
        #expect(GuessChecker.isCalled(name, in: text) == expected)
    }

    @Test func 참석자를_적은_회의에서만_이름을_묻는다() throws {
        let asks = request(), plain = request(mine: [])
        #expect(asks.asksNames && !plain.asksNames)
        #expect(Prompt.meeting(asks).contains("참석자(아직 어느 화자인지 모름): 정하린, 오민석, 지안") && !Prompt.meeting(plain).contains("참석자"))
        #expect(Prompt.instruction(for: plain) == Prompt.instruction && Prompt.instruction(for: asks).contains("이름 맞추기"))
        func required(_ request: SummaryRequest) throws -> [String] {
            let body = try #require(try JSONSerialization.jsonObject(with: GeminiProvider.body(for: request)) as? [String: Any]), config = body["generationConfig"] as? [String: Any]
            return try #require((config?["responseJsonSchema"] as? [String: Any])?["required"] as? [String])
        }
        #expect(try required(asks).contains("names") && !required(plain).contains("names"))
        // 모두 맞춘 뒤에는 묻지 않는다
        #expect(!request(SpeakerNames([.person(1): "정하린", .person(2): "오민석", .person(3): "지안"])).asksNames)
    }

    @Test func 답에_추측이_없어도_읽고_있으면_확인해서_읽는다() throws {
        let plain = #"{"title":"제목","overview":[],"decisions":[],"actions":[],"topics":[]"#
        #expect(try GeminiProvider.summary(fromJSON: Data((plain + "}").utf8), for: request()).guesses.isEmpty)
        let named = Data((plain + #","names":[{"speaker":"화자 1","name":"정하린","sources":[1]},{"speaker":"화자 2","name":"홍길동","sources":[2]}]}"#).utf8)
        #expect(try GeminiProvider.summary(fromJSON: named, for: request()).guesses.map(\.name) == ["정하린"])
        #expect(try GeminiProvider.summary(fromJSON: named, for: request(mine: [])).guesses.isEmpty)
        #expect(!String(decoding: try JSONEncoder().encode(GeminiProvider.summary(fromJSON: named, for: request())), as: UTF8.self).contains("guesses"))
    }

    // MARK: 다시 받아쓰기

    private func talk(_ parts: [(Speaker, Double, Double)]) -> [Segment] { parts.enumerated().map { Segment(id: $0 + 1, speaker: $1.0, start: $1.1, end: $1.2, text: "말") } }
    private let names = SpeakerNames([.person(1): "하린", .person(2): "민석"])
    private var before: [Segment] { talk([(.person(1), 0, 10), (.person(2), 10, 20), (.person(1), 20, 30), (.person(3), 30, 40)]) }

    @Test func 번호가_서로_바뀌어도_이름은_말한_사람을_따라간다() {
        let after = talk([(.person(2), 0, 9.8), (.person(1), 9.8, 20), (.person(2), 20, 30), (.person(3), 30, 40)])
        let (kept, asks) = NameCarrier.carry(names, from: before, to: after)
        #expect(kept == SpeakerNames([.person(2): "하린", .person(1): "민석"]) && asks.isEmpty)
    }

    @Test func 사람이_갈리거나_섞이면_옮기지_않고_다시_묻는다() {
        // 하린의 말이 둘로 갈렸다
        let split = NameCarrier.carry(names, from: before, to: talk([(.person(1), 0, 10), (.person(2), 10, 20), (.person(4), 20, 30), (.person(3), 30, 40)]))
        #expect(split.names == SpeakerNames([.person(2): "민석"]) && split.asks == [NameGuess(speaker: .person(1), name: "하린", sources: [])])
        // 하린과 화자 3이 한 사람으로 합쳐졌다
        let mixed = NameCarrier.carry(names, from: before, to: talk([(.person(1), 0, 10), (.person(2), 10, 20), (.person(1), 20, 40)]))
        #expect(mixed.names == SpeakerNames([.person(2): "민석"]) && mixed.asks == [NameGuess(speaker: .person(1), name: "하린", sources: [])])
        #expect(split.asks[0].wasConfirmed)
    }

    @Test func 한_사람만_남으면_내_말에_남의_이름을_붙이지_않는다() {
        let (kept, asks) = NameCarrier.carry(names, from: before, to: talk([(.me, 0, 40)]))
        #expect(kept == SpeakerNames() && asks.isEmpty)
    }

    @Test func 같은_이름으로_합쳐_둔_두_화자는_함께_옮긴다() {
        let joined = SpeakerNames([.person(1): "하린", .person(3): "하린"])
        let (kept, asks) = NameCarrier.carry(joined, from: before, to: talk([(.person(1), 0, 10), (.person(2), 10, 20), (.person(1), 20, 30), (.person(3), 30, 40)]))
        #expect(kept == joined && asks.isEmpty)
    }

    @Test func 전에_없던_말이_대부분이면_옮기지_않는다() {
        let (kept, asks) = NameCarrier.carry(names, from: talk([(.person(1), 0, 2), (.person(2), 10, 20)]), to: talk([(.person(2), 0, 9), (.person(1), 10, 20)]))
        #expect(kept == SpeakerNames([.person(1): "민석"]) && asks == [NameGuess(speaker: .person(2), name: "하린", sources: [])])
    }

    @Test func 함께_말한_화상_상대와_내_말을_섞어_세지_않는다() {
        let talk = talk([(.me, 0, 10), (.remote(1), 0, 10), (.remote(2), 10, 20)]), names = SpeakerNames([.remote(1): "민수"])
        #expect(NameCarrier.carry(names, from: talk, to: talk).names == names)
        let moved = NameCarrier.carry(SpeakerNames([.person(1): "하린"]), from: self.talk([(.person(1), 0, 10)]), to: self.talk([(.remote(1), 0, 10)]))
        #expect(moved.names == SpeakerNames() && moved.asks.isEmpty)
    }

    @Test func 전에_한_말의_대부분이_사라졌으면_옮기지_않는다() {
        let (kept, asks) = NameCarrier.carry(names, from: talk([(.person(1), 0, 100), (.person(2), 100, 110)]), to: talk([(.person(2), 99, 100), (.person(1), 100, 110)]))
        #expect(kept == SpeakerNames([.person(1): "민석"]) && asks.map(\.name) == ["하린"])
    }

    @Test func 이름을_바꿔_둔_나에게도_남의_이름을_옮기지_않는다() {
        let (kept, _) = NameCarrier.carry(SpeakerNames([.me: "정하린", .person(1): "민석"]), from: talk([(.me, 0, 1), (.person(1), 1, 20)]), to: talk([(.me, 0, 20)]))
        #expect(kept == SpeakerNames())
    }

    // MARK: 처리하는 길

    private struct Ear: SpeechRecognizer {
        let engine = SpeechEngine.apple
        func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
            ((0..<30).map { TimedWord(" 말\($0).", start: Double($0), end: Double($0) + 0.9, speaker: speaker) }, 30)
        }
    }

    /// 정해 준 사람 수가 없으면 `heard`명, 있으면 그 수까지 `most`명으로 나눈다. 받은 사람 수를 적어 둔다
    private actor Asked { var people: [Int?] = []; func add(_ count: Int?) { people.append(count) } }
    private struct Voices: SpeakerSeparator {
        let heard: Int, most: Int, asked: Asked
        func turns(in url: URL, people: Int?, words: [TimedWord]) async throws -> [SpeakerTurn] {
            await asked.add(people)
            let count = people.map { min($0, most) } ?? heard
            return (0..<30).map { SpeakerTurn(speaker: $0 % count + 1, start: Double($0), end: Double($0) + 1) }
        }
    }

    private actor Answer: SummaryProvider {
        var requests: [SummaryRequest] = []
        func summarize(_ request: SummaryRequest) async throws -> MeetingSummary {
            requests.append(request)
            var summary = MeetingSummary(title: "제목", overview: [], decisions: [], actions: [.init(text: "화자 1이 맡은 일", owner: "화자 1", sources: [1])], topics: [], model: "가짜")
            summary.guesses = [NameGuess(speaker: .person(1), name: "하린", sources: [1])]
            return summary
        }
    }

    private func run(_ attendees: Attendees, heard: Int, most: Int, people: Int? = nil, staysLocal: Bool = false) async throws -> (meeting: Meeting, folder: MeetingStore.Folder, asked: [Int?], requests: [SummaryRequest], store: MeetingStore) {
        let store = MeetingStore(root: place.url.appending(path: UUID().uuidString)), meeting = Meeting(title: "회의", people: people, attendees: attendees, staysLocal: staysLocal)
        let folder = try store.create(meeting), asked = Asked(), answer = Answer()
        try Data().write(to: folder.audio.appending(path: "mic.m4a"))
        let done = await MeetingProcessor(store: store, separator: Voices(heard: heard, most: most, asked: asked), engines: SpeechEngines(local: [Ear()])).process(meeting, in: folder, provider: answer, expectsCloud: false)
        return (done, folder, await asked.people, await answer.requests, store)
    }

    @Test func 이름보다_적게_나뉘면_그_수로_한_번_더_보고_많으면_줄이지_않는다() async throws {
        let same = try await run(Attendees(mine: ["하린"]), heard: 2, most: 5)
        #expect(same.asked == [nil] && same.meeting.notice == nil)
        let quiet = try await run(Attendees(mine: ["하린", "민석"]), heard: 2, most: 3)
        #expect(quiet.asked == [nil, 3] && quiet.meeting.notice == nil)
        let absent = try await run(Attendees(mine: ["하린", "민석"]), heard: 2, most: 2)
        #expect(absent.meeting.notice?.contains("나까지 3명인데 목소리는 2명") == true)
        let guest = try await run(Attendees(mine: ["하린"]), heard: 3, most: 5)
        #expect(guest.asked == [nil] && guest.meeting.notice?.contains("나까지 2명인데 목소리는 3명") == true)
        #expect(Set(guest.store.transcript(in: guest.folder).map(\.speaker)).count == 3)
        let chosen = try await run(Attendees(mine: ["하린"]), heard: 3, most: 5, people: 2)
        #expect(chosen.asked == [2])
    }

    @Test func 추측은_이름에_쓰지_않고_회의에_남긴다() async throws {
        let done = try await run(Attendees(mine: ["하린"]), heard: 2, most: 2)
        #expect(done.requests.map(\.attendees.mine) == [["하린"]] && done.meeting.names == SpeakerNames())
        #expect(done.store.meeting(in: done.folder)?.openGuesses == [NameGuess(speaker: .person(1), name: "하린", sources: [1])])
        #expect(done.store.summary(in: done.folder)?.actions.first?.owner == "화자 1")
        #expect(try !String(contentsOf: done.folder.markdown, encoding: .utf8).contains("하린"))
    }

    @Test func 이_맥에서만인_회의는_이름도_보내지_않는다() async throws {
        let done = try await run(Attendees(mine: ["하린"]), heard: 2, most: 2, staysLocal: true)
        #expect(done.requests.isEmpty && done.meeting.guesses.isEmpty && done.meeting.freeNames(for: .person(1)) == ["하린"])
    }

    @Test func 다시_정리해도_전에_확인한_이름을_먼저_묻는다() async throws {
        let store = MeetingStore(root: place.url.appending(path: UUID().uuidString)), answer = Answer()
        var meeting = Meeting(title: "회의", status: .ready, attendees: Attendees(mine: ["하린", "민석"]), staysLocal: false)
        meeting.guesses = [NameGuess(speaker: .person(1), name: "민석", sources: []), NameGuess(speaker: .person(2), name: "하린", sources: [2])]
        let folder = try store.create(meeting)
        try store.save(talk([(.person(1), 0, 1), (.person(2), 1, 2)]), in: folder)
        let done = await MeetingProcessor(store: store, separator: nil).resummarize(meeting, in: folder, provider: answer)
        #expect(done.guesses == [NameGuess(speaker: .person(1), name: "민석", sources: [])])
    }

    @Test func 아이폰_회의의_추측을_확인하기_전에는_고친_것으로_보지_않는다() {
        var meeting = Meeting(title: "회의")
        let before = MeetingContent(meeting, [], nil, "").digest
        meeting.attendees = Attendees(mine: ["하린"])
        meeting.guesses = [NameGuess(speaker: .person(1), name: "하린", sources: [1])]
        #expect(MeetingContent(meeting, [], nil, "").digest == before)
    }
}
