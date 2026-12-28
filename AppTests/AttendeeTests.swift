import Foundation
import NotetakerKit
import Testing

/// 참석자를 적고, 추측을 확인하고, 다시 받아쓸 때 이름이 어디로 가는지 본다.
@Suite(.serialized) @MainActor
final class AttendeeTests {
    private let root = URL(filePath: "/tmp/nt-apptests", directoryHint: .isDirectory).appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private var store: MeetingStore { MeetingStore(root: root) }

    deinit { try? FileManager.default.removeItem(at: root) }

    /// 앞의 절반은 화자 `first`, 뒤의 절반은 다른 화자가 말한 것으로 나눈다
    private struct Halves: SpeakerSeparator {
        func turns(in url: URL, people: Int?, words: [TimedWord]) async throws -> [SpeakerTurn] { [.init(speaker: 1, start: 0, end: 10), .init(speaker: 2, start: 10, end: 20)] }
    }

    private struct Ear: SpeechRecognizer {
        let engine = SpeechEngine.apple
        func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
            ((0..<20).map { TimedWord(" 말\($0).", start: Double($0), end: Double($0) + 1, speaker: speaker) }, 20)
        }
    }

    private func model(_ provider: SlowSummary) -> AppModel { AppModel(store: store, separator: Halves(), fakes: (provider, SpeechEngines(local: [Ear()]))) }

    /// - Parameter speakers: 앞의 절반과 뒤의 절반을 말한 사람
    private func add(_ speakers: [Speaker] = [.person(1), .person(2)], names: [Speaker: String] = [:], guesses: [NameGuess] = []) throws -> UUID {
        var meeting = Meeting(title: "회의", status: .ready, attendees: Attendees(mine: ["하린", "민석"]), staysLocal: false)
        meeting.names = SpeakerNames(names)
        meeting.guesses = guesses
        let folder = try store.create(meeting)
        try Data().write(to: folder.audio.appending(path: "mic.m4a"))
        try store.save([Segment(id: 1, speaker: speakers[0], start: 0, end: 10, text: "안녕하세요. 하린입니다."), Segment(id: 2, speaker: speakers[1], start: 10, end: 20, text: "네.")], in: folder)
        try store.save(MeetingSummary(title: "정리", overview: [.init(text: "화자 1이 말함", sources: [1])], decisions: [], actions: [.init(text: "일", owner: "화자 1", sources: [1])], topics: [], model: "가짜"), in: folder)
        return meeting.id
    }

    private func saved(_ id: UUID) throws -> (meeting: Meeting, folder: MeetingStore.Folder) { try #require(store.loadAll().first { $0.0.id == id }) }

    @Test func 추측을_확인하면_말과_할_일의_담당이_모두_바뀐다() throws {
        let id = try add(guesses: [NameGuess(speaker: .person(1), name: "하린", sources: [1]), NameGuess(speaker: .person(2), name: "민석", sources: [2])])
        let model = model(SlowSummary()), guess = try #require(model.item(id)?.meeting.openGuesses.first)
        #expect(model.item(id)?.summary?.actions[0].owner == "화자 1")
        model.renameSpeaker(guess.speaker, in: id, to: guess.name)
        let after = try saved(id)
        #expect(after.meeting.names == SpeakerNames([.person(1): "하린"]) && after.meeting.openGuesses.map(\.name) == ["민석"])
        #expect(store.summary(in: after.folder)?.actions[0].owner == "하린" && store.summary(in: after.folder)?.overview[0].text == "하린이 말함")
        #expect(try String(contentsOf: after.folder.markdown, encoding: .utf8).contains("**하린**"))
        model.dismiss(try #require(model.item(id)?.meeting.openGuesses.first), in: id)
        #expect(try saved(id).meeting.openGuesses.isEmpty && saved(id).meeting.names.custom == ["하린"])
    }

    @Test func 번호가_바뀌는_다시_받아쓰기에서_이름은_말한_사람을_따라간다() async throws {
        // 전에는 뒤에 말한 사람이 화자 1이었다. 다시 받아쓰면 먼저 말한 사람이 화자 1이다
        let id = try add([.person(2), .person(1)], names: [.person(1): "민석", .person(2): "하린"]), provider = SlowSummary(), model = model(provider)
        await provider.open()
        model.retranscribe(id, people: nil, remotePeople: nil, staysLocal: false)
        for _ in 0..<500 where model.item(id)?.meeting.status != .ready { try await Task.sleep(for: .milliseconds(10)) }
        let names = SpeakerNames([.person(1): "하린", .person(2): "민석"])
        #expect(model.item(id)?.meeting.names == names)
        #expect(try saved(id).meeting.names == names)
        #expect(model.item(id)?.transcript.first?.speaker == .person(1))
        #expect(await provider.requests.map(\.names) == [names])
    }

    @Test func 치다_만_이름도_녹음을_마치면_남는다() async throws {
        let meeting = Meeting(title: "회의", status: .recording, staysLocal: true), folder = try store.create(meeting)
        let recorder = Recorder(meeting: meeting, folder: folder, store: store)
        recorder.draft.attendees.add("하린", isRemote: false)
        #expect(store.meeting(in: folder)?.attendees == Attendees(mine: ["하린"]))
        recorder.draft.remote = "지안"
        #expect(store.meeting(in: folder)?.attendees == Attendees(mine: ["하린"]))
        _ = await recorder.stop()
        #expect(store.meeting(in: folder)?.attendees == Attendees(mine: ["하린"], remote: ["지안"]))
    }

    @Test func 쓰던_이름은_붙인_이름과_적은_참석자에서_모은다() throws {
        _ = try add(names: [.person(1): "지안"])
        #expect(model(SlowSummary()).usedNames == ["지안", "하린", "민석"])
    }
}
