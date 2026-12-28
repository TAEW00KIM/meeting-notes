import Foundation
import NotetakerKit
import Testing

/// 아이폰에서 온 회의가 맥의 목록에 나타나고, 사람이 하던 일을 건드리지 않으며, Claude의 정리가 돌아가는지 본다.
@Suite(.serialized) @MainActor
final class PhoneInboxTests {
    private let root = URL(filePath: "/tmp/nt-apptests", directoryHint: .isDirectory).appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private var mac: MeetingStore { MeetingStore(root: root.appending(path: "mac")) }
    private var phone: MeetingStore { MeetingStore(root: root.appending(path: "phone")) }
    private var mailbox: Mailbox { Mailbox(root: root.appending(path: "mail")) }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func add(_ title: String = "가짜 회의") throws -> (UUID, MeetingStore.Folder) {
        let meeting = Meeting(title: title, status: .ready, staysLocal: false), folder = try phone.create(meeting)
        try Data(repeating: 7, count: 5000).write(to: folder.audio.appending(path: "mic.m4a"))
        try phone.save([Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "글")], in: folder)
        try phone.save(MeetingSummary(title: "", overview: [], decisions: [], actions: [.init(text: "늘 나오는 일", sources: [1])], topics: [], model: "gemini-4-hydrogen", createdAt: Date(timeIntervalSince1970: 1_798_000_000)), in: folder)
        return (meeting.id, folder)
    }

    private func model(_ provider: SlowSummary) -> AppModel {
        let model = AppModel(store: mac, separator: nil, fakes: (provider, SpeechEngines()))
        model.phoneMail.connect(mailbox)
        return model
    }

    private func send(wantsClaude: Bool = false) async { await PhoneMail(store: phone, mailbox: mailbox).send(wantsClaude: wantsClaude) }

    private func until(_ what: Comment, _ isTrue: () async -> Bool) async {
        for _ in 0..<500 {
            if await isTrue() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("기다려도 되지 않음: \(what)")
    }

    @Test func 목록에_나타나고_고치고_찾고_다시_켜도_그대로다() async throws {
        let (id, _) = try add("찾을 회의")
        await send()
        let model = model(SlowSummary())
        await model.phoneMail.run()
        #expect(model.items.map(\.id) == [id] && model.items[0].phone != nil && model.items[0].canEdit)
        #expect(model.items[0].folder.recordings.count == 1 && MeetingSearch.hits(in: model.items, for: "찾을").count == 1)
        model.rename(id, to: "맥에서 붙인 제목")
        let again = AppModel(store: mac, separator: nil, fakes: (SlowSummary(), SpeechEngines()))
        #expect(again.items.map(\.meeting.title) == ["맥에서 붙인 제목"] && again.items[0].phone != nil)
    }

    @Test func 치던_메모가_있으면_바꾸지_않고_맥의_글을_지킨다() async throws {
        let (id, folder) = try add()
        await send()
        let model = model(SlowSummary())
        await model.phoneMail.run()
        model.typeMemo(id, "맥에서 치던 메모")
        try phone.saveMemo("아이폰 메모", in: folder)
        await send()
        await model.phoneMail.run()
        #expect(model.item(id)?.memo == "")
        model.saveTyped()
        await model.phoneMail.run()
        #expect(model.item(id)?.memo == "맥에서 치던 메모" && model.item(id)?.phone?.keptMine == true)
        #expect(mac.memo(in: try #require(model.item(id)).folder) == "맥에서 치던 메모")
    }

    @Test func 받은_회의를_Claude로_정리해_한_번만_돌려보낸다() async throws {
        let (id, folder) = try add()
        await send(wantsClaude: true)
        let provider = SlowSummary(model: "claude-opus-5-6"), model = model(provider)
        await provider.open()
        let box = PhoneMail(store: phone, mailbox: mailbox)
        await model.phoneMail.run()
        await until("돌아온 정리") { await box.replies().count == 1 }
        await until("맥의 표시") { model.item(id)?.phone?.wantsSummary == false }
        for returned in await box.replies() {
            #expect(try phone.apply(returned, in: folder))
            await box.discard(returned)
        }
        #expect(phone.summary(in: folder)?.isByClaude == true)
        for _ in 0..<3 {
            await send(wantsClaude: true)
            await model.phoneMail.run()
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(await provider.requests.count == 1)
        #expect(await box.replies().isEmpty)
        // 맥이 스스로 정리한 것은 사람이 고친 것이 아니다. 아이폰에서 고치면 따라간다
        try phone.saveMemo("아이폰 메모", in: folder)
        await send(wantsClaude: true)
        await model.phoneMail.run()
        #expect(model.item(id)?.memo == "아이폰 메모" && model.item(id)?.phone?.keptMine == nil)
    }

    @Test func 정리하는_동안_맥에서_끝낸_할_일은_아이폰의_것으로_덮지_않는다() async throws {
        let (id, folder) = try add()
        await send(wantsClaude: true)
        let provider = SlowSummary(model: "claude-opus-5-6"), model = model(provider)
        await model.phoneMail.run()
        await until("요청") { await provider.requests.count == 1 }
        model.setDone(.init(meeting: id, index: 0), true)
        await provider.open()
        await until("끝") { model.item(id)?.meeting.status == .ready && model.item(id)?.phone?.wantsSummary == false }
        try phone.saveMemo("아이폰 메모", in: folder)
        await send(wantsClaude: true)
        await model.phoneMail.run()
        #expect(model.item(id)?.summary?.actions.contains { $0.text == "늘 나오는 일" && $0.isDone } == true && model.item(id)?.memo == "")
    }

    private func markOnPhone(_ folder: MeetingStore.Folder) throws {
        var meeting = try #require(phone.meeting(in: folder))
        meeting.staysLocal = true
        try phone.save(meeting, in: folder)
    }

    @Test func 정리하는_중에_아이폰에서_표시를_켜면_맥에도_켜지고_정리를_돌려보내지_않는다() async throws {
        let (id, folder) = try add()
        await send(wantsClaude: true)
        let provider = SlowSummary(model: "claude-opus-5-6"), model = model(provider)
        await model.phoneMail.run()
        await until("요청") { await provider.requests.count == 1 }
        try markOnPhone(folder)
        await send(wantsClaude: true)
        await model.phoneMail.run()
        #expect(model.item(id)?.meeting.staysLocal == true)
        await provider.open()
        await until("끝") { model.item(id)?.meeting.status == .ready }
        #expect(mac.meeting(in: try #require(model.item(id)).folder)?.staysLocal == true)
        #expect(await PhoneMail(store: phone, mailbox: mailbox).replies().isEmpty)
        model.resummarize(id)
        #expect(await provider.requests.count == 1 && model.alert != nil)
        Outbound.mark(id, staysLocal: false) {}
    }

    @Test func 맥이_꺼진_동안_켠_표시는_이어_하던_정리보다_먼저_반영한다() async throws {
        let (id, folder) = try add()
        await send()
        let mail = MacMail(store: mac, mailbox: mailbox)
        for arrival in await mail.arrivals() {
            _ = try mac.place(arrival)
            try await mail.finish(arrival)
        }
        // 정리를 맡긴 채 맥 앱이 꺼졌다
        let place = try #require(mac.loadAll().first { $0.0.id == id }).1
        var stopped = try #require(mac.meeting(in: place))
        (stopped.status, stopped.unfinished) = (.summarizing, .summary)
        try mac.save(stopped, in: place)
        try markOnPhone(folder)
        await send()
        let provider = SlowSummary(model: "claude-opus-5-6")
        await provider.open()
        let again = AppModel(store: mac, separator: nil, fakes: (provider, SpeechEngines()))
        try await Task.sleep(for: .milliseconds(300))
        #expect(await provider.requests.isEmpty)
        again.phoneMail.connect(mailbox)
        await until("끝") { again.item(id)?.meeting.status == .ready }
        #expect(await provider.requests.isEmpty)
        #expect(mac.meeting(in: place)?.staysLocal == true)
        Outbound.mark(id, staysLocal: false) {}
    }

    @Test func 맥에서_이_맥에서만으로_두면_정리하지_않고_아이폰의_것으로_풀지_않는다() async throws {
        let (id, folder) = try add()
        await send()
        let provider = SlowSummary(model: "claude-opus-5-6"), model = model(provider)
        await provider.open()
        await model.phoneMail.run()
        model.setStaysLocal(id, true)
        // 아이폰과 맥이 한 프로세스라 메모리의 표시를 함께 쓴다. 아이폰 쪽은 켜지 않은 것으로 둔다. 맥의 것은 파일에 남아 있다
        Outbound.mark(id, staysLocal: false) {}
        try phone.saveMemo("아이폰 메모", in: folder)
        await send(wantsClaude: true)
        await model.phoneMail.run()
        #expect(model.item(id)?.meeting.staysLocal == true && model.item(id)?.memo == "아이폰 메모")
        #expect(await provider.requests.isEmpty)
    }
}

/// 진짜 도구를 부르는 길. 로그인을 잃었다 되찾는 것을 가짜 도구로 본다.
@Suite(.serialized) @MainActor
struct PhoneInboxClaudeTests {
    @Test func 로그인이_풀려_있으면_남겨_두고_Gemini를_골랐으면_그만둔다() async throws {
        let root = URL(filePath: "/tmp/nt-apptests/\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        Setting.store.removeObject(forKey: Setting.summaryMethod)
        defer { Setting.store.removeObject(forKey: Setting.summaryMethod) }
        let phone = MeetingStore(root: root.appending(path: "phone")), mac = MeetingStore(root: root.appending(path: "mac")), mailbox = Mailbox(root: root.appending(path: "mail"))
        let meeting = Meeting(title: "가짜", status: .ready, staysLocal: false), folder = try phone.create(meeting)
        try phone.save([Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "글")], in: folder)
        await PhoneMail(store: phone, mailbox: mailbox).send(wantsClaude: true)
        // 시험 환경에는 도구가 없어 쓸 수 없는 상태다
        let model = AppModel(store: mac, separator: nil)
        model.phoneMail.connect(mailbox)
        await model.phoneMail.run()
        #expect(model.claudeStatus != .ready && model.item(meeting.id)?.phone?.wantsSummary == true && model.item(meeting.id)?.meeting.status == .ready)
        model.choose(.gemini)
        await model.phoneMail.run()
        #expect(model.item(meeting.id)?.phone?.wantsSummary == false && model.item(meeting.id)?.summary == nil)
    }
}
