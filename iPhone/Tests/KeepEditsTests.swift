import Foundation
import NotetakerKit
import Testing
@testable import NotetakerPhone

/// 사람이 고친 글은 저장하지 못한 일이 있었어도, 삭제했다 되살려도 남는다.
@Suite(.serialized) @MainActor
struct KeepEditsTests {
    private let store = MeetingStore(root: URL.temporaryDirectory.appending(path: UUID().uuidString))
    private let meeting: Meeting
    private let folder: MeetingStore.Folder

    init() throws {
        meeting = Meeting(title: "시험", status: .ready, staysLocal: true)
        folder = try store.create(meeting)
        try store.save([Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "받아쓴 글")], in: folder)
        try store.save(MeetingSummary(title: "", overview: [], decisions: [], actions: [.init(text: "안내문", sources: [1])], topics: [], model: "m"), in: folder)
    }

    /// 처리는 끝났지만 저장 공간이 모자라 끝났다는 표시를 적지 못한 것
    private func leaveUnfinished() throws {
        var stale = meeting
        stale.status = .transcribing
        stale.unfinished = .redo
        try store.save(stale, in: folder)
    }

    private func edit(_ model: AppModel, _ text: String) {
        var draft = SentenceDraft(model.items[0].transcript[0])
        draft.text = text
        model.edit(meeting.id, [draft])
    }

    private func lock(_ isLocked: Bool) throws { try FileManager.default.setAttributes([.posixPermissions: isLocked ? 0o555 : 0o755], ofItemAtPath: folder.url.path) }

    @Test func 고친_회의는_다시_켜도_다시_받아쓸_것으로_남지_않는다() throws {
        for change in 0..<3 {
            try store.save(meeting, in: folder)
            let model = AppModel(store: store)
            try leaveUnfinished()
            switch change {
            case 0: edit(model, "고친 글")
            case 1: model.setDone(meeting.id, action: 0, true)
            default: model.saveMemo(meeting.id, "메모")
            }
            let again = AppModel(store: store).items[0]
            #expect(again.meeting.status == .ready && again.meeting.unfinished == nil, "\(change)")
        }
        let last = AppModel(store: store).items[0]
        #expect(last.transcript[0].text == "고친 글" && last.summary?.actions[0].isDone == true && last.memo == "메모")
    }

    @Test func 되살린_회의를_다시_받아쓰지_않는다() throws {
        let model = AppModel(store: store)
        edit(model, "고친 글")
        try leaveUnfinished()
        model.delete(meeting.id)
        model.restore(try #require(model.deleted.first))
        #expect(model.items[0].meeting.status == .ready && model.items[0].transcript[0].text == "고친 글")
        #expect(AppModel(store: store).items[0].meeting.status == .ready)
    }

    @Test func 저장하지_못한_글은_삭제하기_전에_다시_저장한다() throws {
        let model = AppModel(store: store)
        try lock(true)
        edit(model, "고친 글")
        model.saveMemo(meeting.id, "메모")
        #expect(model.alert != nil && store.transcript(in: folder)[0].text == "받아쓴 글")
        // 아직 저장할 수 없으면 삭제하지 않고 알린다
        model.alert = nil
        model.delete(meeting.id)
        #expect(model.items.count == 1 && model.deleted.isEmpty && model.alert != nil)
        try lock(false)
        model.delete(meeting.id)
        let deleted = try #require(store.deleted().first)
        #expect(store.transcript(in: deleted.folder)[0].text == "고친 글" && store.memo(in: deleted.folder) == "메모")
    }

    @Test func 저장하지_못한_글은_다음_기회에_저장한다() throws {
        let model = AppModel(store: store)
        model.typeMemo(meeting.id, "치던 메모")
        try lock(true)
        edit(model, "고친 글")
        model.saveTyped()
        // 저장하지 못한 채 다시 정리하거나 받아쓰면 디스크의 옛 글을 읽어 온다. 시작하지 않고 알린다
        model.alert = nil
        model.retranscribe(meeting.id, people: nil, staysLocal: true)
        #expect(model.items[0].meeting.status == .ready && model.alert != nil)
        try lock(false)
        model.saveTyped()
        #expect(store.transcript(in: folder)[0].text == "고친 글" && store.memo(in: folder) == "치던 메모")
    }

    @Test func 고치지_않은_것은_다시_쓰지_않는다() throws {
        // 읽을 수 없는 글을 빈 글로 덮으면 되살릴 길이 없다
        let file = folder.url.appending(path: "transcript.json"), odd = Data("{읽을 수 없음".utf8)
        try odd.write(to: file)
        let model = AppModel(store: store)
        model.saveMemo(meeting.id, "메모")
        model.rename(meeting.id, to: "새 제목")
        #expect(try Data(contentsOf: file) == odd && store.memo(in: folder) == "메모")
    }
}
