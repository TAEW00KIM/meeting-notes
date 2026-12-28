import Foundation
import NotetakerKit
import Testing

/// 처리하는 동안 사람이 한 일이 남는지 본다. 화면이 보는 값과 파일에 남은 값을 모두 확인한다.
@Suite(.serialized) @MainActor
final class EditWhileProcessingTests {
    private let root = URL(filePath: "/tmp/nt-apptests", directoryHint: .isDirectory).appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private let ear = SlowEar()
    private var store: MeetingStore { MeetingStore(root: root) }

    deinit { try? FileManager.default.removeItem(at: root) }

    // MARK: 준비

    private func add(_ title: String, status: Meeting.Status = .ready, speakers: [Speaker] = [.person(1), .person(2)], names: [Speaker: String] = [:], wantsSummary: Bool = true) throws -> UUID {
        var meeting = Meeting(title: title, status: status, wantsSummary: wantsSummary, staysLocal: false)
        meeting.names = SpeakerNames(names)
        let folder = try store.create(meeting)
        try Data().write(to: folder.audio.appending(path: "mic.m4a"))
        let label = meeting.names.label(speakers[0]) ?? ""
        if !speakers.isEmpty {
            try store.save(speakers.enumerated().map { Segment(id: $0 + 1, speaker: $1, start: Double($0), end: Double($0) + 1, text: "처음 글 \($0 + 1)") }, in: folder)
            try store.save(MeetingSummary(title: "옛 정리", overview: [.init(text: "\(label)이 말함", sources: [1])], decisions: [], actions: [.init(text: "늘 나오는 일", owner: label, sources: [1])], topics: [], model: "가짜", createdAt: .distantPast), in: folder)
        }
        return meeting.id
    }

    private func model(_ provider: SlowSummary) -> AppModel {
        AppModel(store: store, separator: nil, fakes: (provider, SpeechEngines(cloud: FakeRecognizer(engine: .gemini, ear: ear), local: [FakeRecognizer(engine: .apple, ear: ear)])))
    }

    private func until(_ what: Comment, _ isTrue: () async -> Bool) async {
        for _ in 0..<500 {
            if await isTrue() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("기다려도 되지 않음: \(what)")
    }

    private func saved(_ id: UUID) throws -> (meeting: Meeting, folder: MeetingStore.Folder, markdown: String) {
        let found = try #require(store.loadAll().first { $0.0.id == id })
        return (found.0, found.1, try String(contentsOf: found.1.markdown, encoding: .utf8))
    }

    // MARK: 요청은 한 번

    @Test func 다른_회의를_처리하는_동안_여러_번_눌러도_한_번만_정리한다() async throws {
        let first = try add("앞 회의"), second = try add("뒤 회의")
        let provider = SlowSummary(), model = model(provider)
        model.resummarize(first)
        await until("앞 회의 요청") { await provider.requests.count == 1 }
        for _ in 1...3 { model.resummarize(second) }
        await provider.open()
        await until("뒤 회의 요청") { await provider.requests.count >= 2 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(await provider.requests.count == 2)
        #expect(model.item(first)?.meeting.status == .ready && model.item(second)?.meeting.status == .ready)
        // 끝난 뒤에는 다시 할 수 있다
        model.resummarize(second)
        await until("다시 한 요청") { await provider.requests.count == 3 }
    }

    // MARK: 이 맥에서만

    @Test func 처리하는_중에_켠_표시는_그_회의에만_남고_풀면_정리된다() async throws {
        let first = try add("앞 회의"), second = try add("뒤 회의")
        let provider = SlowSummary(), model = model(provider)
        model.resummarize(first)
        await until("앞 회의 요청") { await provider.requests.count == 1 }
        // 뒤 회의는 차례를 기다리는 중, 앞 회의는 답을 기다리는 중이다
        model.resummarize(second)
        model.setStaysLocal(first, true)
        model.setStaysLocal(second, true)
        #expect(try saved(first).meeting.staysLocal == true)
        await provider.open()
        await until("둘 다 끝") { [first, second].allSatisfy { model.item($0)?.meeting.status == .ready } }
        // 이미 간 답은 쓰고, 기다리던 것은 보내지 않는다. 전에 한 정리는 남는다
        #expect(await provider.requests.count == 1)
        #expect(model.item(first)?.summary?.title == "새로 지은 제목")
        #expect(model.item(second)?.summary?.title == "옛 정리" && model.item(second)?.meeting.problem == LocalOnly().localizedDescription)
        #expect(try saved(first).meeting.staysLocal == true && saved(second).meeting.staysLocal == true)
        model.resummarize(second)
        #expect(model.alert == LocalOnly().localizedDescription)
        model.setStaysLocal(second, false)
        #expect(model.item(second)?.meeting.problem == nil)
        model.resummarize(second)
        await until("푼 뒤의 요청") { await provider.requests.count == 2 }
        await until("끝") { model.item(second)?.summary?.title == "새로 지은 제목" }
    }

    // MARK: 고친 것이 남는다

    @Test func 정리하는_동안_바꾼_사람_이름이_새_정리에도_남는다() async throws {
        let id = try add("회의"), provider = SlowSummary(), model = model(provider)
        model.resummarize(id)
        await until("요청") { await provider.requests.count == 1 }
        model.renameSpeaker(.person(1), in: id, to: "하린")
        await provider.open()
        await until("끝") { model.item(id)?.summary?.title == "새로 지은 제목" }
        let item = try #require(model.item(id)), saved = try saved(id)
        #expect(item.meeting.names.label(.person(1)) == "하린" && saved.meeting.names.label(.person(1)) == "하린")
        for summary in [item.summary, store.summary(in: saved.folder)] {
            #expect(summary?.actions.map(\.owner) == ["하린", "화자 2", nil])
            #expect(summary?.actions[0].text == "하린이 맡은 일" && summary?.overview[0].text == "하린과 화자 2가 이야기함")
        }
        #expect(saved.markdown.contains("하린") && !saved.markdown.contains("화자 1"))
    }

    @Test func 두_사람의_이름을_서로_바꿔도_섞이지_않는다() async throws {
        let id = try add("회의", names: [.person(1): "하린", .person(2): "도윤"]), provider = SlowSummary(), model = model(provider)
        model.resummarize(id)
        await until("요청") { await provider.requests.count == 1 }
        model.renameSpeaker(.person(1), in: id, to: "도윤")
        model.renameSpeaker(.person(2), in: id, to: "하린")
        await provider.open()
        await until("끝") { model.item(id)?.summary?.title == "새로 지은 제목" }
        #expect(model.item(id)?.summary?.actions.map(\.owner) == ["도윤", "하린", nil])
        #expect(model.item(id)?.summary?.overview[0].text == "도윤과 하린가 이야기함" || model.item(id)?.summary?.overview[0].text == "도윤과 하린이 이야기함")
    }

    @Test func 정리에_실패하면_남은_옛_정리의_이름을_두_번_바꾸지_않는다() async throws {
        let id = try add("회의", names: [.person(1): "지아"]), provider = SlowSummary(fails: true), model = model(provider)
        model.resummarize(id)
        await until("요청") { await provider.requests.count == 1 }
        model.renameSpeaker(.person(1), in: id, to: "서지아")
        await provider.open()
        await until("끝") { model.item(id)?.meeting.status == .ready && model.item(id)?.meeting.problem != nil }
        #expect(model.item(id)?.meeting.names.label(.person(1)) == "서지아")
        #expect(model.item(id)?.summary?.overview[0].text == "서지아가 말함" && model.item(id)?.summary?.actions[0].owner == "서지아")
        #expect(try saved(id).meeting.names.label(.person(1)) == "서지아")
    }

    @Test func 정리하는_동안_고친_제목과_문장과_할_일과_메모가_남는다() async throws {
        let id = try add("회의"), provider = SlowSummary(), model = model(provider)
        model.resummarize(id)
        await until("요청") { await provider.requests.count == 1 }
        model.rename(id, to: "내가 붙인 제목")
        model.setText("손으로 고친 글", of: 1, in: id)
        model.setSpeaker(.person(1), of: [2], in: id)
        model.setDone(.init(meeting: id, index: 0), true)
        model.saveMemo(id, "덧붙인 말")
        await provider.open()
        await until("끝") { model.item(id)?.summary?.title == "새로 지은 제목" }
        let item = try #require(model.item(id)), saved = try saved(id)
        #expect(item.meeting.title == "내가 붙인 제목" && saved.meeting.title == "내가 붙인 제목" && saved.meeting.titleIsCustom)
        for transcript in [item.transcript, store.transcript(in: saved.folder)] {
            #expect(transcript.first?.text == "손으로 고친 글" && transcript.first?.raw == "처음 글 1" && transcript.last?.speaker == .person(1))
        }
        #expect(item.summary?.actions.last?.isDone == true && store.summary(in: saved.folder)?.actions.last?.isDone == true)
        #expect(item.memo == "덧붙인 말" && store.memo(in: saved.folder) == "덧붙인 말")
        #expect(["내가 붙인 제목", "손으로 고친 글", "덧붙인 말"].allSatisfy(saved.markdown.contains))
    }

    @Test func 이름이_들어간_할_일도_끝냈다는_표시가_남는다() async throws {
        let id = try add("회의"), provider = SlowSummary(), model = model(provider)
        await provider.open()
        model.resummarize(id)
        await until("첫 정리") { model.item(id)?.summary?.title == "새로 지은 제목" && model.item(id)?.meeting.status == .ready }
        model.setDone(.init(meeting: id, index: 0), true)
        await provider.close()
        model.resummarize(id)
        await until("요청") { await provider.requests.count == 2 }
        model.renameSpeaker(.person(1), in: id, to: "하린")
        await provider.open()
        await until("끝") { model.item(id)?.meeting.status == .ready }
        for summary in [model.item(id)?.summary, store.summary(in: try saved(id).folder)] {
            #expect(summary?.actions.map(\.text) == ["하린이 맡은 일", "화자 2이 맡은 일", "늘 나오는 일"])
            #expect(summary?.actions.map(\.isDone) == [true, false, false])
        }
    }

    @Test func 받아쓰는_동안_바꾼_제목은_정리가_끝나기_전에도_파일에_있다() async throws {
        let id = try add("회의", status: .waiting, speakers: [.me]), provider = SlowSummary()
        let folder = try #require(store.loadAll().first { $0.0.id == id }).1
        try FileManager.default.removeItem(at: folder.url.appending(path: "transcript.json"))
        let app = model(provider)
        await until("받아쓰기 시작") { await self.ear.used.count == 1 }
        app.rename(id, to: "내가 붙인 제목")
        await ear.open()
        await until("정리 시작") { await provider.requests.count == 1 }
        // 이때 앱이 꺼져도 제목이 남는다
        #expect(try saved(id).meeting.title == "내가 붙인 제목")
        await provider.open()
        await until("끝") { app.item(id)?.meeting.status == .ready }
        #expect(try saved(id).meeting.title == "내가 붙인 제목")
    }

    @Test func 다시_받아써_사람이_달라지면_옛_이름을_버리고_그_뒤에_붙인_이름은_남긴다() async throws {
        let id = try add("회의", names: [.person(1): "옛 이름"]), provider = SlowSummary(), model = model(provider)
        await ear.open()
        model.retranscribe(id, people: 1, remotePeople: nil, staysLocal: false)
        await until("정리 시작") { await provider.requests.count == 1 }
        #expect(model.item(id)?.meeting.names.custom == [])
        model.renameSpeaker(.me, in: id, to: "하린")
        await provider.open()
        await until("끝") { model.item(id)?.meeting.status == .ready }
        #expect(try saved(id).meeting.names.custom == ["하린"])
        #expect(model.item(id)?.summary?.actions[0].owner == "하린")
    }

    // MARK: 목록을 다시 읽어도 기다리던 일이 남는다

    @Test func 다른_녹음을_마쳐도_이_맥에서만_받아쓰기로_한_회의를_보내지_않는다() async throws {
        let busy = try add("앞 회의"), id = try add("뒤 회의", wantsSummary: false)
        let provider = SlowSummary(), model = model(provider)
        await ear.open()
        model.resummarize(busy)
        await until("앞 회의 요청") { await provider.requests.count == 1 }
        model.retranscribe(id, people: 2, remotePeople: nil, staysLocal: true)
        model.reload()  // 녹음을 마칠 때 부른다
        #expect(model.item(id)?.meeting.status == .waiting)
        await provider.open()
        await until("받아쓰기") { await !self.ear.used.isEmpty }
        await until("끝") { model.item(id)?.meeting.status == .ready }
        #expect(await ear.used == [.apple])
        #expect(try saved(id).meeting.staysLocal == true && saved(id).meeting.people == 2)
    }

    @Test func 다른_녹음을_마친_뒤_다시_눌러도_한_번만_정리한다() async throws {
        let first = try add("앞 회의"), second = try add("뒤 회의")
        let provider = SlowSummary(), model = model(provider)
        model.resummarize(first)
        await until("앞 회의 요청") { await provider.requests.count == 1 }
        model.resummarize(second)
        model.reload()
        model.resummarize(second)
        await provider.open()
        await until("뒤 회의 요청") { await provider.requests.count >= 2 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(await provider.requests.count == 2)
    }
}
