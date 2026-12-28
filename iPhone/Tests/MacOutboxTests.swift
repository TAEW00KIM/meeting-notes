import Foundation
import NotetakerKit
import Testing
@testable import NotetakerPhone

/// 아이폰 앱의 모델이 보내고 받는 것. 맥 쪽은 `MacMail`을 그대로 쓴다.
@Suite(.serialized) @MainActor
final class MacOutboxTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var phone: MeetingStore { MeetingStore(root: root.appending(path: "phone")) }
    private var mac: MeetingStore { MeetingStore(root: root.appending(path: "mac")) }
    private var mailbox: Mailbox { Mailbox(root: root.appending(path: "mail")) }

    init() {
        // 새로 깐 앱은 iCloud로 보내기를 허락하기 전이라 아무것도 보내지 않는다
        Consent.icloud.set(true)
        Setting.store.removeObject(forKey: Setting.showsOnMac)
        Setting.store.removeObject(forKey: Setting.summarizesOnMac)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func add(staysLocal: Bool = false) throws -> UUID {
        let meeting = Meeting(title: "가짜 회의", status: .ready, staysLocal: staysLocal), folder = try phone.create(meeting)
        try Data(repeating: 7, count: 5000).write(to: folder.audio.appending(path: "mic.m4a"))
        try phone.save([Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "받아쓴 글")], in: folder)
        try phone.save(summary("gemini-4-hydrogen", 1_798_000_000), in: folder)
        return meeting.id
    }

    private func summary(_ model: String, _ seconds: Double) -> MeetingSummary {
        MeetingSummary(title: "", overview: [.init(text: "화자 1이 맡음", sources: [1])], decisions: [], actions: [.init(text: "안내문", owner: "화자 1", sources: [1])], topics: [], model: model, createdAt: Date(timeIntervalSince1970: seconds))
    }

    private var files: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: "mail/to-mac").path)) ?? []).filter { !$0.hasPrefix(".") } }
    private var sent: Int { files.count { !$0.hasSuffix(".hold") } }
    /// 표시를 켰다고 맥에 알린 회의
    private var held: [String] { files.filter { $0.hasSuffix(".hold") }.map { String($0.prefix(36)) } }

    /// 맥이 받아 Claude로 정리하고 돌려보낸 셈 친다.
    private func summarizeOnMac() async throws {
        let mail = MacMail(store: mac, mailbox: mailbox)
        for arrival in await mail.arrivals() where try mac.place(arrival) != nil { try await mail.finish(arrival) }
        for (_, folder) in mac.loadAll() where mac.beginPending(in: folder) {
            try mac.save(summary("claude-opus-5-6", 1_798_000_900), in: folder)
            try await mail.answer(folder)
        }
    }

    private func model() -> AppModel {
        let model = AppModel(store: phone)
        model.mac.connect(mailbox)
        return model
    }

    /// 1초마다 스스로도 돌므로 끝날 때까지 되풀이한다
    private func until(_ what: Comment, _ model: AppModel, _ isTrue: () -> Bool) async {
        for _ in 0..<100 {
            await model.mac.run()
            if isTrue() { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
        Issue.record("기다려도 되지 않음: \(what)")
    }

    @Test func 맥의_정리로_바뀌고_끝낸_할_일과_이름은_남는다() async throws {
        let id = try add(), model = model()
        await until("보냄", model) { sent == 2 }
        #expect(model.mac.line(model.items[0].meeting) == "맥에서 회의노트를 켜면 나타납니다")
        try await summarizeOnMac()
        model.setDone(id, action: 0, true)
        model.renameSpeaker(.person(1), in: id, to: "민수")
        await until("돌아온 정리", model) { model.items[0].summary?.isByClaude == true }
        #expect(model.items[0].summary?.actions == [.init(text: "안내문", owner: "민수", sources: [1], isDone: true)])
        #expect(AppModel(store: phone).items[0].summary == model.items[0].summary)
        try await summarizeOnMac()
        await until("맥이 받음", model) { sent == 0 && model.mac.states[id] == .received }
        #expect(model.mac.line(model.items[0].meeting) == "맥에서도 볼 수 있음")
    }

    @Test func 글을_고치면_돌아온_정리로_덮지_않는다() async throws {
        let id = try add(), model = model()
        await until("보냄", model) { sent == 2 }
        try await summarizeOnMac()
        var draft = SentenceDraft(model.items[0].transcript[0])
        draft.text = "고친 글"
        model.edit(id, [draft])
        await until("다시 보냄", model) { sent == 1 }
        #expect(model.items[0].summary?.isByClaude == false && model.items[0].transcript[0].text == "고친 글")
    }

    @Test func 표시를_켜면_거두고_풀면_보낸다() async throws {
        let free = try add(), held = try add(staysLocal: true), model = model()
        await until("보냄", model) { sent == 2 }
        let marked = try #require(model.item(held)).meeting
        #expect(model.mac.states[held] == nil && model.mac.line(marked)?.contains("맥으로 보내지 않습니다") == true)
        model.setStaysLocal(free, true)
        // 보냈던 회의만 알린다. 처음부터 표시가 있던 회의의 번호는 나가지 않는다
        await until("거두고 알림", model) { sent == 0 && self.held == [free.uuidString] }
        model.setStaysLocal(held, false)
        await until("풀어서 보냄", model) { sent == 2 && model.mac.states[held] != nil }
        #expect(model.mac.states[free] == nil)
        Outbound.mark(free, staysLocal: false) {}
    }

    @Test func 맥에서_보기를_끄면_보내지_않고_거둔다() async throws {
        _ = try add()
        let model = model()
        await until("보냄", model) { sent == 2 }
        Setting.store.set(false, forKey: Setting.showsOnMac)
        await until("거둠", model) { sent == 0 }
        #expect(model.mac.line(model.items[0].meeting) == nil)
        Setting.store.removeObject(forKey: Setting.showsOnMac)
        await until("다시 보냄", model) { sent == 2 }
    }

    @Test func 허락하지_않았으면_켜져_있어도_보내지_않는다() async throws {
        Consent.icloud.set(false)
        defer { Consent.icloud.set(true) }
        _ = try add()
        let model = model()
        Setting.store.set(true, forKey: Setting.showsOnMac)
        defer { Setting.store.removeObject(forKey: Setting.showsOnMac) }
        model.mac.now()
        try await Task.sleep(for: .seconds(1))
        #expect(files.isEmpty && !MacOutbox.isOn)
    }
}
