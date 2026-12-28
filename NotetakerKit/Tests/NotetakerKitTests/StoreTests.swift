import Foundation
import Testing
@testable import NotetakerKit

struct StoreTests {
    let folder: TemporaryFolder
    let store: MeetingStore

    init() throws {
        folder = try TemporaryFolder()
        store = MeetingStore(root: folder.url)
    }

    @Test func 제목이_같아도_폴더가_겹치지_않는다() throws {
        let meeting = Meeting(title: "a/b: 회의", startedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let first = try store.create(meeting), second = try store.create(meeting)
        #expect(first != second)
        #expect(!first.url.lastPathComponent.contains(":"))
        #expect(store.loadAll().count == 2)
    }

    #if os(macOS)
    /// 홈 폴더를 다른 계정도 볼 수 있는 맥이 있다
    @Test func 저장_폴더는_나만_읽는다() throws {
        func mode() throws -> Int? { try FileManager.default.attributesOfItem(atPath: folder.url.path)[.posixPermissions] as? Int }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.url.path)
        store.closeToOthers()
        #expect(try mode() == 0o700)
        for write in [{ _ = try store.create(Meeting(title: "회의")) }, { try store.saveGlossary("용어") }, { _ = try store.workbench() }] {
            try FileManager.default.removeItem(at: folder.url)
            try write()
            #expect(try mode() == 0o700)
        }
    }
    #endif

    @Test func 저장한_것을_그대로_읽는다() throws {
        var meeting = Meeting(title: "회의", startedAt: Date(timeIntervalSince1970: 1_800_000_000), status: .recording)
        let target = try store.create(meeting)
        meeting.duration = 61
        try store.save(meeting, in: target)
        try store.save([Segment(id: 1, speaker: .me, start: 0, end: 1, text: "안녕", raw: "안년")], in: target)
        try store.saveMemo("메모", in: target)
        #expect(store.loadAll().first?.0 == meeting)
        #expect(store.transcript(in: target).first?.raw == "안년")
        #expect(store.memo(in: target) == "메모")
    }

    @Test func 망가진_폴더가_있어도_나머지는_읽는다() throws {
        _ = try store.create(Meeting(title: "멀쩡"))
        try FileManager.default.createDirectory(at: folder.url.appending(path: "빈 폴더"), withIntermediateDirectories: true)
        let broken = try store.create(Meeting(title: "깨짐"))
        try Data("{".utf8).write(to: broken.url.appending(path: "meeting.json"))
        #expect(store.loadAll().map(\.0.title) == ["멀쩡"])
    }

    @Test func 회의록에_요약과_메모와_글이_들어간다() {
        let summary = MeetingSummary(
            title: "t", overview: [.init(text: "요약문", sources: [1])], decisions: [],
            actions: [.init(text: "쿼리 고치기", owner: "상대", due: "금요일까지", sources: [1]), .init(text: "안내문", sources: [1], isDone: true)],
            topics: [], model: "m"
        )
        let text = Markdown.document(Meeting(title: "배포 회의"), summary: summary, memo: "내 메모", transcript: [Segment(id: 1, speaker: .other, start: 65, end: 66, text: "네")])
        #expect(text.contains("- [ ] 쿼리 고치기 (상대, 금요일까지)"))
        #expect(text.contains("- [x] 안내문\n"))
        #expect(!text.contains("결정한 것"))
        #expect(text.contains("내 메모"))
        #expect(text.contains("1:05 **화상 상대** 네"))
    }

    @Test func 정리가_실패해도_받아쓴_글과_전에_한_정리는_남는다() async throws {
        struct Broken: SummaryProvider { func summarize(_ request: SummaryRequest) async throws -> MeetingSummary { throw SummaryError.truncated } }
        let meeting = Meeting(title: "회의", status: .ready, staysLocal: false)
        let target = try store.create(meeting)
        try store.save([Segment(id: 1, speaker: .me, start: 0, end: 1, text: "안녕")], in: target)
        let old = MeetingSummary(title: "전", overview: [.init(text: "전에 한 것", sources: [1])], decisions: [], actions: [], topics: [], model: "m", createdAt: Date(timeIntervalSince1970: 0))
        try store.save(old, in: target)
        let result = await MeetingProcessor(store: store, separator: nil).resummarize(meeting, in: target, provider: Broken())
        #expect(result.status == .ready)
        #expect(result.problem == SummaryError.truncated.localizedDescription)
        #expect(store.summary(in: target) == old)
        #expect(store.transcript(in: target).count == 1)
    }

    @Test func 다시_정리해도_끝낸_할_일_표시가_남는다() async throws {
        struct Same: SummaryProvider {
            func summarize(_ request: SummaryRequest) async throws -> MeetingSummary {
                MeetingSummary(title: "새 제목", overview: [], decisions: [], actions: [.init(text: "가", sources: [1]), .init(text: "나", sources: [1])], topics: [], model: "m")
            }
        }
        let meeting = Meeting(title: "직접 쓴 제목", titleIsCustom: true, status: .ready, staysLocal: false)
        let target = try store.create(meeting)
        try store.save([Segment(id: 1, speaker: .me, start: 0, end: 1, text: "안녕")], in: target)
        try store.save(MeetingSummary(title: "", overview: [], decisions: [], actions: [.init(text: "가", sources: [1], isDone: true)], topics: [], model: "m"), in: target)
        let result = await MeetingProcessor(store: store, separator: nil).resummarize(meeting, in: target, provider: Same())
        #expect(result.title == "직접 쓴 제목")
        #expect(store.summary(in: target)?.actions.map(\.isDone) == [true, false])
    }
}
