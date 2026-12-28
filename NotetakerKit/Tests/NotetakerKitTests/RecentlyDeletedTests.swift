import Foundation
import Testing
@testable import NotetakerKit

struct RecentlyDeletedTests {
    private let home: TemporaryFolder
    private let store: MeetingStore
    private let day = 86_400.0
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    init() throws {
        home = try TemporaryFolder()
        store = MeetingStore(root: home.url)
    }

    /// 이름을 붙이고 할 일을 끝내고 메모와 녹음까지 있는 회의
    @discardableResult private func fullMeeting(_ title: String = "예약 서비스 배포", status: Meeting.Status = .ready) throws -> MeetingStore.Folder {
        var meeting = Meeting(title: title, titleIsCustom: true, startedAt: Date(timeIntervalSince1970: 1_797_000_000), duration: 61, status: status, staysLocal: false)
        meeting.names.set("정아린", for: .person(1))
        let folder = try store.create(meeting)
        try store.save([Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "안녕", raw: "안년")], in: folder)
        try store.save(MeetingSummary(title: title, overview: [], decisions: [], actions: [.init(text: "안내문", sources: [1], isDone: true)], topics: [], model: "m"), in: folder)
        try store.saveMemo("메모", in: folder)
        try store.writeMarkdown(meeting, in: folder)
        try Data((0..<9000).map { UInt8($0 % 251) }).write(to: folder.audio.appending(path: "mic.m4a"))
        return folder
    }

    /// 폴더 안의 모든 파일과 내용
    private func files(_ url: URL) throws -> [String: Data] {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: url.path)
        return try Dictionary(uniqueKeysWithValues: paths.compactMap { path in
            var isFolder: ObjCBool = false
            let file = url.appending(path: path)
            _ = FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder)
            return isFolder.boolValue ? nil : (path, try Data(contentsOf: file))
        })
    }

    /// 손으로 만든 묶음. 이름을 마음대로 붙인다
    private func plant(_ bundle: String, _ title: String) throws {
        let folder = try fullMeeting(title), target = store.deletedRoot.appending(path: bundle)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: folder.url, to: target.appending(path: folder.url.lastPathComponent))
    }

    private var bundles: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: store.deletedRoot.path)) ?? []).sorted() }

    @Test func 삭제했다_되살리면_모든_파일이_그대로다() throws {
        let folder = try fullMeeting(), before = try files(folder.url), meeting = store.loadAll()[0].0
        #expect(before.count == 6)
        try store.moveToDeleted(folder, now: now)
        #expect(store.loadAll().isEmpty && !FileManager.default.fileExists(atPath: folder.url.path))
        let item = try #require(store.deleted(now: now).first)
        #expect(item.meeting == meeting && item.deletedAt == now && item.daysLeft(now: now) == 30)
        #expect(try files(item.folder.url) == before)
        let restored = try store.restore(item)
        #expect(restored.url.lastPathComponent == folder.url.lastPathComponent)
        #expect(try files(restored.url) == before)
        #expect(store.loadAll().map(\.0) == [meeting] && store.deleted(now: now).isEmpty && bundles.isEmpty)
    }

    @Test func 삼십일이_지나야_지운다() throws {
        try store.moveToDeleted(fullMeeting(), now: now)
        store.eraseExpired(now: now + 29 * day)
        #expect(store.deleted(now: now + 29 * day).first?.daysLeft(now: now + 29 * day) == 1)
        store.eraseExpired(now: now + 30 * day - 1, uptime: 0)
        store.eraseExpired(now: now + 31 * day - 2, uptime: day - 1)
        #expect(store.deleted(now: now + 31 * day).count == 1)
        // 30일이 지난 것을 처음 본 때부터 하루
        store.eraseExpired(now: now + 32 * day - 3, uptime: 2 * day - 2)
        #expect(store.deleted(now: now + 32 * day).first?.daysLeft(now: now + 32 * day) == 1)
        store.eraseExpired(now: now + 32 * day - 2, uptime: 2 * day - 1)
        #expect(bundles.isEmpty)
    }

    @Test func 삭제한_시각을_모르거나_미래면_남긴다() throws {
        let id = UUID().uuidString
        let names = ["이름없음", "abc-\(id)", "\(Int(now.timeIntervalSince1970 + day))-\(id)", "1700000000", "1700000000-\(id)", "-1700000000-\(id)", "99999999999999999999-\(id)", "지움-아님"]
        for (index, name) in names.enumerated() { try plant(name, "회의 \(index)") }
        store.eraseExpired(now: now)
        let left = store.deleted(now: now)
        #expect(left.count == names.count && left.allSatisfy { $0.deletedAt == nil && $0.daysLeft(now: now) == nil })
        // 남긴 것도 직접 되살리고 지울 수 있다
        _ = try store.restore(left[0])
        try store.erase(left[1])
        #expect(store.loadAll().count == 1 && store.deleted(now: now).count == names.count - 2)
    }

    @Test func 시계가_뒤로_틀어진_채_삭제해도_시계를_맞춘_뒤_30일을_센다() throws {
        let folder = try fullMeeting(), started = store.loadAll()[0].0.startedAt
        try store.moveToDeleted(folder, now: started - 200 * day)
        #expect(store.deleted(now: started - 200 * day).first?.deletedAt == nil)
        store.eraseExpired(now: started + day)
        #expect(store.deleted(now: started + day).first?.daysLeft(now: started + day) == 29)
    }

    @Test func 날짜를_앞당긴_채_열어도_바로_지우지_않는다() throws {
        try store.moveToDeleted(fullMeeting(), now: now)
        store.eraseExpired(now: now + 40 * day)
        #expect(store.deleted(now: now + 40 * day).count == 1)
        store.eraseExpired(now: now + 1)
        #expect(store.deleted(now: now + 1).first?.daysLeft(now: now + 1) == 30)
    }

    /// 날짜와 켠 뒤 흐른 시간(일)을 차례로 바꾸며 앱을 연다. 돌려주는 값은 회의가 남아 있는지
    private func open(_ visits: [(date: Double, uptime: Double)]) throws -> Bool {
        try store.moveToDeleted(fullMeeting(), now: now)
        for visit in visits { store.eraseExpired(now: now + visit.date * day, uptime: visit.uptime * day) }
        let isLeft = !bundles.isEmpty
        for item in store.deleted(now: now) { try store.erase(item) }
        return isLeft
    }

    @Test func 날짜를_어떻게_돌려도_실제로_하루가_지나기_전에는_지우지_않는다() throws {
        // 실제로는 몇 분 사이의 일
        #expect(try open([(40, 5), (100, 5.001)]))
        #expect(try open([(40, 5), (0.1, 5.001), (42, 5.002)]))
        #expect(try open([(40, 5), (-3, 5.001), (45, 5.002), (400, 5.003)]))
        #expect(try open([(100, 5), (40, 5.001), (42, 5.002)]))
        // 앞당긴 날짜로 처음 보고 되돌린 뒤, 정말 30일이 지나면 그때부터 하루를 다시 센다
        #expect(try open([(40, 5), (0.1, 5.1), (30, 35)]))
        #expect(try !open([(40, 5), (0.1, 5.1), (30, 35), (31, 36)]))
        // 기기를 다시 켜면 켠 뒤 흐른 시간이 줄어든다. 하루를 다시 센다
        #expect(try open([(30, 60), (31.5, 0.5), (31.6, 0.6)]))
        #expect(try !open([(30, 60), (31.5, 0.5), (32.5, 1.5)]))
        // 다시 켠 뒤 적어 둔 값보다 하루 넘게 켜 두었으면 이미 하루가 넘었다
        #expect(try !open([(30, 1), (33, 2.5)]))
        // 앞당긴 채 하루를 넘게 쓰면 막을 수 없다
        #expect(try !open([(40, 5), (41, 6)]))
    }

    @Test func 기한이_지났다고_적힌_회의도_그대로_되살아난다() throws {
        let folder = try fullMeeting(), before = try files(folder.url)
        try store.moveToDeleted(folder, now: now)
        store.eraseExpired(now: now + 40 * day)
        let restored = try store.restore(#require(store.deleted(now: now + 40 * day).first))
        #expect(try files(restored.url) == before && bundles.isEmpty)
    }

    @Test func 적어_둔_것을_읽을_수_없으면_지우지_않고_다시_센다() throws {
        try store.moveToDeleted(fullMeeting(), now: now)
        for name in [".기한 지남 ", ".기한 지남 1 2 3", ".기한 지남 어제 오늘", ".기한 지남 0"] {
            try Data().write(to: store.deletedRoot.appending(path: bundles[0]).appending(path: name))
            store.eraseExpired(now: now + 40 * day, uptime: 9 * day)
            #expect(store.deleted(now: now + 40 * day).count == 1)
        }
        store.eraseExpired(now: now + 41 * day, uptime: 10 * day)
        #expect(bundles.isEmpty)
    }

    @Test func 자동_정리는_최근_삭제_밖을_건드리지_않는다() throws {
        try store.saveGlossary("Redis = 레디스")
        try fullMeeting()
        // 최근 삭제의 묶음과 똑같은 이름이 밖에 있어도 남는다
        let lookalikes = ["1790000000-\(UUID().uuidString)", "지움-\(UUID().uuidString)"].map { home.url.appending(path: $0) }
        for url in lookalikes { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true); try Data("x".utf8).write(to: url.appending(path: "a")) }
        let before = try files(home.url)
        try store.moveToDeleted(fullMeeting("지울 것"), now: now)
        #expect(try files(home.url) != before)
        store.eraseExpired(now: now + 400 * day, uptime: 0)
        store.eraseExpired(now: now + 401 * day, uptime: day)
        #expect(bundles.isEmpty)
        #expect(try files(home.url) == before)
    }

    @Test func 이름이_같은_회의가_있어도_덮어쓰지_않는다() throws {
        let first = try fullMeeting(), before = try files(first.url)
        try store.moveToDeleted(first, now: now)
        // 같은 이름을 새 회의가 차지했고, 그것도 같은 때에 지운다
        let second = try fullMeeting()
        try store.saveMemo("다른 회의", in: second)
        #expect(second.url.lastPathComponent == first.url.lastPathComponent)
        let other = try files(second.url)
        let restored = try store.restore(#require(store.deleted(now: now).first))
        #expect(restored.url.lastPathComponent == first.url.lastPathComponent + " 2")
        #expect(try files(restored.url) == before && files(second.url) == other)
        try store.moveToDeleted(second, now: now)
        try store.moveToDeleted(restored, now: now)
        #expect(store.deleted(now: now).count == 2 && bundles.count == 2)
    }

    @Test func 옮기지_못하면_회의가_제자리에_남는다() throws {
        let folder = try fullMeeting(), before = try files(folder.url)
        #expect(throws: (any Error).self) { try store.moveToDeleted(MeetingStore.Folder(url: home.url.appending(path: "없는 회의")), now: now) }
        #expect(bundles.isEmpty)
        // 최근 삭제 자리에 폴더를 만들 수 없을 때
        try FileManager.default.removeItem(at: store.deletedRoot)
        try Data().write(to: store.deletedRoot)
        #expect(throws: (any Error).self) { try store.moveToDeleted(folder, now: now) }
        #expect(try files(folder.url) == before)
    }

    @Test func 옮기거나_지우다_꺼진_자리를_치운다() throws {
        try fullMeeting()
        let half = store.deletedRoot.appending(path: "지움-\(UUID().uuidString)/반쯤 지운 회의/audio")
        try FileManager.default.createDirectory(at: half, withIntermediateDirectories: true)
        try Data("{\"title\":\"x\"}".utf8).write(to: half.deletingLastPathComponent().appending(path: "meeting.json"))
        try plant("지움-\(UUID().uuidString)", "지우다 만 회의")
        let empty = store.deletedRoot.appending(path: "\(Int(now.timeIntervalSince1970))-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        #expect(store.deleted(now: now).isEmpty)
        store.eraseExpired(now: now)
        #expect(bundles == [empty.lastPathComponent])
        store.eraseExpired(now: now + 30 * day, uptime: 0)
        store.eraseExpired(now: now + 31 * day, uptime: day)
        #expect(bundles.isEmpty && store.loadAll().count == 1)
    }

    @Test func 하다_만_회의도_최근_삭제에_있으면_이어_하기에_나오지_않는다() throws {
        try fullMeeting("남은 회의")
        for status in [Meeting.Status.recording, .waiting, .transcribing, .summarizing] { try store.moveToDeleted(fullMeeting("지운 회의", status: status), now: now) }
        #expect(store.loadAll().map(\.0.title) == ["남은 회의"])
        #expect(store.deleted(now: now).count == 4)
    }

    @Test func 이미_없는_것을_완전히_지워도_실패하지_않는다() throws {
        try store.moveToDeleted(fullMeeting(), now: now)
        let item = try #require(store.deleted(now: now).first)
        try store.erase(item)
        try store.erase(item)
        #expect(bundles.isEmpty)
        #expect(throws: (any Error).self) { try store.restore(item) }
    }
}
