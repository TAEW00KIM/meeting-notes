import Foundation
import NotetakerKit
import Testing

/// 사람이 고친 글은 저장하기 전에 회의를 지우거나 다시 해도, 한 번 저장하지 못했어도 남는다.
@Suite(.serialized) @MainActor
final class KeepEditsTests {
    private let root = URL(filePath: "/tmp/nt-apptests", directoryHint: .isDirectory).appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private let store: MeetingStore
    private let id: UUID
    private let folder: MeetingStore.Folder
    private let provider = SlowSummary()
    private let model: AppModel

    init() throws {
        store = MeetingStore(root: root)
        let meeting = Meeting(title: "회의", status: .ready, staysLocal: false)
        id = meeting.id
        folder = try store.create(meeting)
        try store.save([Segment(id: 1, speaker: .me, start: 0, end: 1, text: "받아쓴 글")], in: folder)
        try store.save(MeetingSummary(title: "", overview: [], decisions: [], actions: [.init(text: "늘 나오는 일", sources: [1])], topics: [], model: "가짜"), in: folder)
        model = AppModel(store: store, separator: nil, fakes: (provider, SpeechEngines(local: [])))
    }

    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.url.path)
        try? FileManager.default.removeItem(at: root)
    }

    private func lock(_ isLocked: Bool) throws { try FileManager.default.setAttributes([.posixPermissions: isLocked ? 0o555 : 0o755], ofItemAtPath: folder.url.path) }

    private func finish() async throws {
        await provider.open()
        for _ in 0..<300 where model.item(id)?.meeting.status != .ready { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func 치던_메모를_앱을_끌_때와_다시_정리하기_전에_저장한다() async throws {
        model.typeMemo(id, "치던 메모")
        model.saveTyped()
        #expect(store.memo(in: folder) == "치던 메모")
        model.typeMemo(id, "더 친 메모")
        model.resummarize(id)
        try await finish()
        #expect(await provider.requests.first?.memo == "더 친 메모")
        #expect(model.item(id)?.memo == "더 친 메모" && store.memo(in: folder) == "더 친 메모")
    }

    @Test func 저장하지_못한_글이_있으면_다시_정리를_시작하지_않고_글을_지킨다() async throws {
        try lock(true)
        model.setText("고친 글", of: 1, in: id)
        model.setDone(.init(meeting: id, index: 0), true)
        model.alert = nil
        model.resummarize(id)
        model.retranscribe(id, people: nil, remotePeople: nil, staysLocal: true)
        #expect(model.item(id)?.meeting.status == .ready && model.alert != nil)
        model.reload()  // 다른 녹음을 마칠 때 부른다
        #expect(model.item(id)?.transcript.first?.text == "고친 글")
        try lock(false)
        model.resummarize(id)
        try await finish()
        #expect(await provider.requests.map { $0.transcript[0].text } == ["고친 글"])
        #expect(store.transcript(in: folder).first?.text == "고친 글" && model.item(id)?.transcript.first?.text == "고친 글")
        #expect(store.summary(in: folder)?.actions.first { $0.text == "늘 나오는 일" }?.isDone == true)
    }

    @Test func 저장하지_못한_글이_있으면_지우지_않고_알린다() throws {
        model.typeMemo(id, "치던 메모")
        try lock(true)
        model.moveToTrash(id)
        #expect(model.items.count == 1 && model.alert != nil)
        try lock(false)
        model.saveTyped()
        #expect(store.memo(in: folder) == "치던 메모")
    }

    @Test func 끝났다고_적지_못한_회의도_다음에_고칠_때_함께_적는다() async throws {
        model.resummarize(id)
        for _ in 0..<300 where await provider.requests.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        try lock(true)
        try await finish()
        #expect(store.meeting(in: folder)?.status == .summarizing)
        try lock(false)
        model.setText("그 뒤에 고친 글", of: 1, in: id)
        let saved = store.meeting(in: folder)
        #expect(saved?.status == .ready && saved?.unfinished == nil && store.transcript(in: folder).first?.text == "그 뒤에 고친 글")
    }

    @Test func 읽을_수_없는_글을_빈_글로_덮지_않는다() throws {
        let file = folder.url.appending(path: "transcript.json"), odd = Data("{읽을 수 없음".utf8)
        try odd.write(to: file)
        model.reload()
        model.saveMemo(id, "메모")
        model.rename(id, to: "새 제목")
        #expect(try Data(contentsOf: file) == odd && store.memo(in: folder) == "메모")
    }
}
