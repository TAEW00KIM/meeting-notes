import Foundation
import NotetakerKit
import Testing

/// 처리하다 앱이 꺼진 뒤 다시 켰을 때. 앞 앱의 가짜는 끝까지 답하지 않게 두고, 같은 폴더로 새 앱을 만든다.
@Suite(.serialized) @MainActor
final class ResumeTests {
    private let root = URL(filePath: "/tmp/nt-apptests", directoryHint: .isDirectory).appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private var store: MeetingStore { MeetingStore(root: root) }

    deinit { try? FileManager.default.removeItem(at: root) }

    private struct App {
        let model: AppModel
        let ear = SlowEar()
        let provider = SlowSummary()

        @MainActor init(_ store: MeetingStore) {
            model = AppModel(store: store, separator: nil, fakes: (provider, SpeechEngines(cloud: FakeRecognizer(engine: .gemini, ear: ear), local: [FakeRecognizer(engine: .apple, ear: ear)])))
        }

        func open() async { await ear.open(); await provider.open() }
    }

    private func add(_ title: String, wantsSummary: Bool = true, tracks: [String] = ["mic"]) throws -> UUID {
        let meeting = Meeting(title: title, status: .ready, wantsSummary: wantsSummary, staysLocal: false)
        let folder = try store.create(meeting)
        for track in tracks { try Data().write(to: folder.audio.appending(path: "\(track).m4a")) }
        try store.save([Segment(id: 1, speaker: .me, start: 0, end: 1, text: "처음 글")], in: folder)
        return meeting.id
    }

    private func until(_ what: Comment, _ isTrue: () async -> Bool) async {
        for _ in 0..<300 {
            if await isTrue() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("기다려도 되지 않음: \(what)")
    }

    private func isDone(_ app: App, _ id: UUID) -> Bool { app.model.item(id)?.meeting.status == .ready }

    // MARK: 이어 한다

    @Test func 기다리던_다시_받아쓰기와_다시_정리를_고른_설정_그대로_이어_한다() async throws {
        let busy = try add("앞 회의"), local = try add("이 맥에서만", wantsSummary: false), summary = try add("정리만", wantsSummary: false)
        let first = App(store)
        first.model.resummarize(busy)
        await until("앞 회의 요청") { await first.provider.requests.count == 1 }
        first.model.retranscribe(local, people: 2, remotePeople: 3, staysLocal: true)
        first.model.resummarize(summary)

        let second = App(store)
        await second.open()
        await until("모두 끝") { [busy, local, summary].allSatisfy { isDone(second, $0) } }
        #expect(await second.ear.used == [.apple])
        #expect(second.model.item(local)?.transcript.first?.text == "새로 받아쓴 글입니다.")
        let meeting = try #require(store.loadAll().first { $0.0.id == local }).0
        #expect(meeting.people == 2 && meeting.remotePeople == 3 && meeting.staysLocal == true)
        // 정리하지 않기로 한 회의라도 직접 누른 정리는 이어 한다
        #expect(await second.provider.requests.count == 2)
        #expect(second.model.item(summary)?.summary != nil && second.model.item(local)?.summary == nil)
    }

    @Test func 받아쓰는_중에_꺼지면_다시_받아쓴다() async throws {
        let id = try add("회의"), first = App(store)
        first.model.retranscribe(id, people: nil, remotePeople: nil, staysLocal: false)
        await until("받아쓰기 시작") { await first.ear.used.count == 1 }

        let second = App(store)
        await second.open()
        await until("끝") { isDone(second, id) }
        #expect(await second.ear.used == [.gemini])
        #expect(second.model.item(id)?.transcript.first?.text == "새로 받아쓴 글입니다.")
        #expect(second.model.item(id)?.summary?.title == "새로 지은 제목")
    }

    // MARK: 두 번 보내지 않는다

    @Test func 새_글을_받은_뒤_정리하다_꺼지면_녹음을_다시_보내지_않는다() async throws {
        let id = try add("회의"), first = App(store)
        await first.ear.open()
        first.model.retranscribe(id, people: nil, remotePeople: nil, staysLocal: false)
        await until("정리 시작") { await first.provider.requests.count == 1 }

        let second = App(store)
        await second.open()
        await until("끝") { isDone(second, id) }
        #expect(await second.ear.used.isEmpty)
        #expect(await second.provider.requests.count == 1)
        #expect(second.model.item(id)?.transcript.first?.text == "새로 받아쓴 글입니다.")

        let third = App(store)
        await third.open()
        try await Task.sleep(for: .milliseconds(200))
        #expect(await third.ear.used.isEmpty)
        #expect(await third.provider.requests.isEmpty)
    }

    @Test func 두_트랙_가운데_받은_답은_다시_보내지_않는다() async throws {
        let id = try add("회의", tracks: ["mic", "system"]), first = App(store)
        await first.ear.answer(1)
        first.model.retranscribe(id, people: nil, remotePeople: nil, staysLocal: false)
        await until("둘째 트랙") { await first.ear.used.count == 2 }

        let second = App(store)
        await second.open()
        await until("끝") { isDone(second, id) }
        #expect(await second.ear.used.count == 1)
        #expect(second.model.item(id)?.transcript.count == 2)
        // 끝난 뒤 다시 누르면 새로 받는다
        second.model.retranscribe(id, people: nil, remotePeople: nil, staysLocal: false)
        await until("다시 끝") { await second.ear.used.count == 3 }
    }

    // MARK: 끝없이 되풀이하지 않는다

    @Test func 세_번_끝내지_못하면_멈추고_까닭을_보인다() async throws {
        let id = try add("회의"), first = App(store)
        first.model.retranscribe(id, people: nil, remotePeople: nil, staysLocal: false)
        await until("첫 번째") { await first.ear.used.count == 1 }
        for _ in 2...3 {
            let next = App(store)
            await until("이어 하기") { await next.ear.used.count == 1 }
        }
        let last = App(store)
        await last.open()
        await until("멈춤") { isDone(last, id) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(await last.ear.used.isEmpty)
        #expect(await last.provider.requests.isEmpty)
        #expect(last.model.item(id)?.meeting.problem?.contains("3번 시작했지만") == true)
        #expect(last.model.item(id)?.transcript.first?.text == "처음 글")
        // 직접 다시 누르면 처음부터 센다
        last.model.retranscribe(id, people: nil, remotePeople: nil, staysLocal: false)
        await until("다시 끝") { isDone(last, id) && last.model.item(id)?.transcript.first?.text == "새로 받아쓴 글입니다." }
    }

    @Test func 기다리기만_하다_꺼진_것은_횟수로_세지_않는다() async throws {
        let busy = try add("앞 회의"), id = try add("뒤 회의")
        let first = App(store)
        first.model.resummarize(busy)
        await until("앞 회의") { await first.provider.requests.count == 1 }
        first.model.retranscribe(id, people: nil, remotePeople: nil, staysLocal: false)
        #expect(try #require(store.loadAll().first { $0.0.id == id }).0.attempts == nil)
    }
}
