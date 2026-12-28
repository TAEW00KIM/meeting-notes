import Foundation
import Synchronization
import Testing
@testable import NotetakerKit

/// 아이폰의 회의가 맥에 온전히 한 번만 들어오고, 맥의 정리가 돌아오는지 본다. 우편함은 보통 폴더로 대신한다.
@Suite(.serialized) final class MailTests {
    private let folder: TemporaryFolder
    private let phone: MeetingStore
    private let mac: MeetingStore
    private let mailbox: Mailbox

    init() throws {
        folder = try TemporaryFolder()
        phone = MeetingStore(root: folder.url.appending(path: "phone", directoryHint: .isDirectory))
        mac = MeetingStore(root: folder.url.appending(path: "mac", directoryHint: .isDirectory))
        mailbox = Mailbox(root: folder.url.appending(path: "mail", directoryHint: .isDirectory))
    }

    // MARK: 준비

    private struct Crash: Error {}

    @discardableResult private func add(_ title: String = "가짜 회의", staysLocal: Bool? = false, model: String = "gemini-4-hydrogen") throws -> (Meeting, MeetingStore.Folder) {
        let meeting = Meeting(title: title, startedAt: Date(timeIntervalSince1970: 1_798_000_000), duration: 60, status: .ready, staysLocal: staysLocal)
        let place = try phone.create(meeting)
        try Data((0..<50_000).map { UInt8($0 % 251) } + Array(title.utf8)).write(to: place.audio.appending(path: "mic.m4a"))
        try phone.save([Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "안내문을 쓰겠습니다"), Segment(id: 2, speaker: .person(2), start: 1, end: 2, text: "네")], in: place)
        try phone.save(summary("Gemini 제목", model), in: place)
        try phone.saveMemo("메모", in: place)
        return (try #require(phone.meeting(in: place)), place)
    }

    private func summary(_ title: String, _ model: String, at seconds: Double = 1_798_000_100) -> MeetingSummary {
        MeetingSummary(title: title, overview: [.init(text: "화자 1이 안내문을 맡음", sources: [1])], decisions: [], actions: [.init(text: "안내문 쓰기", owner: "화자 1", sources: [1])], topics: [], model: model, createdAt: Date(timeIntervalSince1970: seconds))
    }

    private func send(crashingAt place: String? = nil, wantsClaude: Bool = true) async {
        // 켤 때마다 새로 만든다. 멈춘 자리 뒤의 일은 하나도 하지 않는다
        let mail = PhoneMail(store: phone, mailbox: mailbox)
        if let place { await mail.setStep { if $0 == place { throw Crash() } } }
        await mail.send(wantsClaude: wantsClaude)
    }

    /// 맥 앱이 하는 순서 그대로: 준비, 넣기, 적고 지우기
    private func receive(crashingAt place: String? = nil) async throws {
        let mail = MacMail(store: mac, mailbox: mailbox)
        if let place { await mail.setStep { if $0 == place { throw Crash() } } }
        for arrival in await mail.arrivals() {
            if place == "넣기 전" { return }
            guard try mac.place(arrival) != nil else { continue }
            if place == "넣은 뒤" { return }
            try? await mail.finish(arrival)
        }
    }

    /// 맥에서 Claude로 정리한 셈 치고 돌려보낸다.
    private func summarizeOnMac(title: String = "Claude 제목", crashes: Bool = false) async throws {
        let mail = MacMail(store: mac, mailbox: mailbox)
        if crashes { await mail.setStep { if $0 == "돌려보냄" { throw Crash() } } }
        for (meeting, place) in mac.loadAll() where mac.beginPending(in: place) {
            var meeting = meeting
            if mac.summary(in: place)?.isByClaude != true {
                runs += 1
                var new = summary(title, "claude-opus-5-6", at: 1_798_000_200 + Double(runs))
                new = new.renamed([.person(1), .person(2)], from: SpeakerNames(), to: meeting.names)
                new.actions = FinishedActions.carry(from: mac.summary(in: place)?.actions ?? [], to: new.actions)
                try mac.save(new, in: place)
                if !meeting.titleIsCustom { meeting.title = title }
                try mac.save(meeting, in: place)
            }
            try? await mail.answer(place)
        }
    }
    private var runs = 0

    @discardableResult private func bringBack(crashes: Bool = false) async throws -> Int {
        let mail = PhoneMail(store: phone, mailbox: mailbox)
        var used = 0
        for returned in await mail.replies() {
            guard let (_, place) = phone.loadAll().first(where: { $0.0.id == returned.meeting }) else { await mail.discard(returned); continue }
            if try phone.apply(returned, in: place) { used += 1 }
            if crashes { return used }
            await mail.discard(returned)
        }
        return used
    }

    private var letters: [String] { mailbox.names(in: .toMac).filter { MailName($0)?.kind != .hold }.sorted() }
    /// "이 아이폰에서만"을 켰다는 알림
    private var notices: [MailName] { mailbox.names(in: .toMac).compactMap(MailName.init).filter { $0.kind == .hold } }

    private func mark(_ id: UUID, _ isOn: Bool, in store: MeetingStore) throws {
        // 두 기기가 한 프로세스라 메모리의 표시는 쓰지 않고 파일로만 켠다
        let (meeting, place) = try #require(store.loadAll().first { $0.0.id == id })
        var changed = meeting
        changed.staysLocal = isOn
        try store.save(changed, in: place)
    }

    /// 맥 앱이 하는 순서: 표시를 켜고, 적고, 알림을 지운다
    private func takeHolds(crashingAt step: String? = nil) async throws {
        let mail = MacMail(store: mac, mailbox: mailbox)
        if let step { await mail.setStep { if $0 == step { throw Crash() } } }
        for hold in await mail.holds() {
            if mac.loadAll().contains(where: { $0.0.id == hold.meeting }) { try mark(hold.meeting, true, in: mac) }
            try? await mail.finish(hold)
        }
    }

    @Test(arguments: ["받은 뒤", "받기 전", "한 번 꺼짐"]) func 받은_회의에_아이폰에서_표시를_켜면_맥의_사본에도_켜진다(when: String) async throws {
        let (meeting, _) = try add("비밀 제목")
        let (other, _) = try add("다른 회의")
        await send()
        if when != "받기 전" { try await receive() }
        try mark(meeting.id, true, in: phone)
        await send(crashingAt: when == "한 번 꺼짐" ? "표시 알림" : nil)
        await send()
        // 나가는 것은 회의 번호와 순서뿐이다. 파일은 비어 있다
        #expect(!notices.isEmpty && notices.allSatisfy { $0.meeting == meeting.id && $0.file.wholeMatch(of: /[0-9A-F-]{36}\.\d+\.hold/) != nil })
        for notice in notices { #expect(try Data(contentsOf: mailbox.url(notice.file, in: .toMac)).isEmpty) }
        #expect(!letters.contains { $0.contains(meeting.id.uuidString) })
        if when == "한 번 꺼짐" { try await takeHolds(crashingAt: "표시 적음") }
        try await takeHolds()
        try await receive()
        #expect(notices.isEmpty)
        #expect(mac.loadAll().first { $0.0.id == meeting.id }?.0.staysLocal == (when == "받기 전" ? nil : true))
        #expect(mac.loadAll().first { $0.0.id == other.id }?.0.staysLocal == false)
        // 한 번 알린 것은 되풀이해 알리지 않는다
        await send()
        #expect(notices.isEmpty)
    }

    @Test func 참석자는_회의와_함께_가고_맥의_추측은_아이폰에서_메모를_고쳐도_남는다() async throws {
        var (meeting, place) = try add()
        meeting.attendees = Attendees(mine: ["하린"])
        try phone.save(meeting, in: place)
        await send()
        try await receive()
        #expect(mac.loadAll()[0].0.attendees == Attendees(mine: ["하린"]))
        try await summarizeOnMac()
        let guess = NameGuess(speaker: .person(1), name: "하린", sources: [1])
        var (mine, folder) = mac.loadAll()[0]
        mine.guesses = [guess]
        try mac.save(mine, in: folder)
        try phone.saveMemo("덧붙인 메모", in: place)
        await send()
        try await receive()
        (mine, folder) = mac.loadAll()[0]
        #expect(mac.memo(in: folder) == "덧붙인 메모" && mac.summary(in: folder)?.isByClaude == true && mine.guesses == [guess])
    }

    @Test func 아이폰에서_표시를_풀어도_맥에서_막아_둔_것은_풀리지_않는다() async throws {
        let (meeting, place) = try add()
        await send(); try await receive()
        try mark(meeting.id, true, in: phone)
        await send(); try await takeHolds()
        try mark(meeting.id, false, in: phone)
        try phone.saveMemo("푼 뒤에 고친 메모", in: place)
        await send(); try await takeHolds(); try await receive()
        let (there, folder) = try #require(mac.loadAll().first)
        #expect(there.staysLocal == true && mac.memo(in: folder) == "푼 뒤에 고친 메모" && letters.isEmpty)
    }

    @Test func 알림보다_늦게_도착한_옛_글은_버리고_표시를_풀고_다시_보낸_것은_받는다() async throws {
        let (meeting, _) = try add()
        await send()
        // iCloud에서 글이 늦게 지워져 맥이 알림을 먼저, 거둔 글을 나중에 본다
        let late = letters, keep = folder.url.appending(path: "late")
        try FileManager.default.createDirectory(at: keep, withIntermediateDirectories: true)
        for name in late { try FileManager.default.copyItem(at: mailbox.url(name, in: .toMac), to: keep.appending(path: name)) }
        try mark(meeting.id, true, in: phone)
        await send(); try await takeHolds()
        for name in late { try FileManager.default.copyItem(at: keep.appending(path: name), to: mailbox.url(name, in: .toMac)) }
        try await receive()
        #expect(mac.loadAll().isEmpty && letters.isEmpty)
        try mark(meeting.id, false, in: phone)
        await send(); try await receive()
        #expect(mac.loadAll().map(\.0.staysLocal) == [false])
    }

    @Test func 보낸_적이_없으면_알리지_않고_없는_회의의_알림은_치운다() async throws {
        try add(staysLocal: true)
        await send()
        #expect(mailbox.names(in: .toMac).isEmpty)
        let (kept, _) = try add()
        await send(); try await receive()
        try mailbox.put({ let file = folder.url.appending(path: "x"); try Data().write(to: file); return file }(), as: MailName.hold(UUID(), order: 1).file, in: .toMac)
        try await takeHolds()
        #expect(notices.isEmpty && mac.loadAll().map(\.0.id) == [kept.id] && mac.loadAll()[0].0.staysLocal == false)
    }

    @Test func 맥에서_보기를_끈_뒤에_표시를_켜도_알린다() async throws {
        let (meeting, _) = try add()
        await send(); try await receive()
        let mail = PhoneMail(store: phone, mailbox: mailbox)
        await mail.withdrawAll()
        try mark(meeting.id, true, in: phone)
        await mail.holdMarked()
        await mail.withdrawAll()
        #expect(notices.map(\.meeting) == [meeting.id] && letters.isEmpty)
        try await takeHolds()
        #expect(mac.loadAll()[0].0.staysLocal == true)
    }
    private var replies: Int { mailbox.names(in: .toPhone).count }

    private func expectSame(_ place: MeetingStore.Folder, _ note: Comment? = nil) throws {
        let all = mac.loadAll()
        #expect(all.count == 1, note)
        let there = try #require(all.first?.1)
        #expect(mac.content(in: there) == phone.content(in: place), note)
        #expect(try Data(contentsOf: there.audio.appending(path: "mic.m4a")) == Data(contentsOf: place.audio.appending(path: "mic.m4a")), note)
        #expect(FileManager.default.fileExists(atPath: there.markdown.path), note)
    }

    // MARK: 맥으로

    @Test func 이미_있던_회의가_맥에_그대로_들어오고_우편함은_빈다() async throws {
        let (meeting, place) = try add()
        await send()
        // 이름에는 제목이 없다
        #expect(letters.count == 2 && letters.allSatisfy { $0.hasPrefix(meeting.id.uuidString) })
        try await receive()
        try expectSame(place)
        #expect(letters.isEmpty && mac.phoneMark(in: mac.loadAll()[0].1) != nil && mac.loadAll()[0].0.staysLocal == false)
        // 달라진 것이 없으면 아무것도 오가지 않는다
        await send()
        #expect(letters.isEmpty)
        #expect(await PhoneMail(store: phone, mailbox: mailbox).states()[meeting.id] == .received)
    }

    @Test(arguments: ["sound 넣음", "녹음 적음", "text 넣음", "글 적음"], [false, true]) func 올리는_중에_꺼져도_한_번만_온전히_들어온다(crash: String, macReadsBetween: Bool) async throws {
        let (_, place) = try add()
        await send(crashingAt: crash)
        // 꺼진 사이에 맥이 먼저 볼 수도 있다
        if macReadsBetween { try await receive() }
        #expect(mac.loadAll().count <= 1)
        await send()
        try await receive()
        try expectSame(place)
        await send()
        try await receive()
        #expect(letters.isEmpty && mac.loadAll().count == 1)
    }

    @Test(arguments: ["준비함", "넣기 전", "넣은 뒤", "받았다고 적음"], [false, true]) func 받는_중에_꺼져도_한_번만_온전히_들어온다(crash: String, isUpdate: Bool) async throws {
        let (meeting, place) = try add()
        await send()
        if isUpdate {
            try await receive()
            var renamed = meeting
            (renamed.title, renamed.titleIsCustom) = ("고친 제목", true)
            try phone.save(renamed, in: place)
            await send()
        }
        try await receive(crashingAt: crash)
        // 꺼진 채로 보아도 목록에는 온전한 회의만 있다
        for (_, there) in mac.loadAll() { #expect(!mac.transcript(in: there).isEmpty && there.recordings.count == 1) }
        try await receive()
        try expectSame(place)
        #expect(letters.isEmpty)
    }

    @Test func 녹음이_다_오지_않았거나_깨졌으면_기다린다() async throws {
        let (meeting, place) = try add()
        await send()
        let sound = try #require(letters.first { $0.hasSuffix("sound") }), file = mailbox.url(sound, in: .toMac), whole = try Data(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        try await receive()
        #expect(mac.loadAll().isEmpty && letters.count == 1)
        try whole.dropLast(10).write(to: file)
        try await receive()
        #expect(mac.loadAll().isEmpty && letters.count == 2)
        try whole.write(to: file)
        try await receive()
        try expectSame(place)
        #expect(mac.loadAll()[0].0.id == meeting.id)
    }

    @Test func 같은_회의가_두_번_와도_하나다() async throws {
        let (_, place) = try add()
        await send()
        let copies = try letters.map { ($0, try Data(contentsOf: mailbox.url($0, in: .toMac))) }
        try await receive()
        for (name, data) in copies { try data.write(to: mailbox.url(name, in: .toMac)) }
        try await receive()
        try expectSame(place)
        #expect(letters.isEmpty)
        // 아이폰에 앱을 다시 깔아 장부가 없어져도 같다
        try FileManager.default.removeItem(at: phone.root.appending(path: ".맥으로 보낸 것.json"))
        await send()
        #expect(letters.count == 2)
        try await receive()
        try expectSame(place)
        #expect(letters.isEmpty)
    }

    @Test func 아이폰에서_고치면_글만_다시_가고_맥의_것이_바뀐다() async throws {
        let (_, place) = try add()
        await send()
        try await receive()
        let there = mac.loadAll()[0].1
        try phone.saveMemo("고친 메모", in: place)
        await send()
        #expect(letters.count == 1 && letters[0].hasSuffix("text"))
        // 받기 전에 또 고치면 새것만 남는다
        try phone.saveMemo("또 고친 메모", in: place)
        await send()
        #expect(letters.count == 1)
        try await receive()
        try expectSame(place)
        #expect(mac.loadAll()[0].1 == there)
    }

    @Test func 맥에서_고친_회의는_덮지_않는다() async throws {
        let (_, place) = try add()
        await send()
        try await receive()
        let there = mac.loadAll()[0].1
        try mac.saveMemo("맥에서 쓴 메모", in: there)
        for memo in ["아이폰에서 쓴 메모", "또 쓴 메모"] {
            try phone.saveMemo(memo, in: place)
            await send()
            try await receive()
            #expect(mac.memo(in: there) == "맥에서 쓴 메모" && mac.loadAll().count == 1 && letters.isEmpty)
        }
        #expect(mac.phoneMark(in: there)?.keptMine == true)
    }

    @Test func 준비하는_사이_맥에서_고치면_바꾸지_않는다() async throws {
        let (_, place) = try add()
        await send()
        try await receive()
        let there = mac.loadAll()[0].1
        try phone.saveMemo("아이폰", in: place)
        await send()
        let mail = MacMail(store: mac, mailbox: mailbox), arrivals = await mail.arrivals()
        try mac.saveMemo("맥", in: there)
        #expect(arrivals.count == 1)
        #expect(try mac.place(arrivals[0]) == nil)
        try await receive()
        #expect(mac.memo(in: there) == "맥" && letters.isEmpty)
    }

    @Test func 한쪽에서_지워도_다른_쪽은_남고_되살아나지_않는다() async throws {
        let (meeting, place) = try add()
        await send()
        try await receive()
        // 맥에서 지운 뒤 아이폰에서 고친다
        try FileManager.default.removeItem(at: mac.loadAll()[0].1.url)
        try phone.saveMemo("고친 메모", in: place)
        await send()
        try await receive()
        #expect(mac.loadAll().isEmpty && letters.isEmpty && phone.loadAll().count == 1)
        // 아이폰에서 지우면 맥의 것은 남는다
        let (second, other) = try add("둘째 회의")
        await send()
        try await receive()
        try phone.moveToDeleted(other)
        await send()
        try await receive()
        #expect(mac.loadAll().map(\.0.id) == [second.id] && phone.loadAll().map(\.0.id) == [meeting.id])
    }

    // MARK: 이 아이폰에서만

    @Test func 표시가_있는_회의는_하나도_나가지_않고_없는_회의는_나간다() async throws {
        let (held, _) = try add("표시한 회의", staysLocal: true), (old, _) = try add("고른 적 없는 회의", staysLocal: nil), (free, _) = try add("보내는 회의")
        await send()
        let ids = Set(letters.compactMap { MailName($0)?.meeting })
        #expect(ids == [free.id] && letters.count == 2)
        #expect(!ids.contains(held.id) && !ids.contains(old.id))
        try await receive()
        #expect(mac.loadAll().map(\.0.id) == [free.id])
        // 풀면 나간다
        for (meeting, place) in phone.loadAll() where meeting.staysLocal != false {
            var meeting = meeting
            meeting.staysLocal = false
            try phone.save(meeting, in: place)
        }
        await send()
        try await receive()
        #expect(mac.loadAll().count == 3 && letters.isEmpty)
    }

    @Test(arguments: ["sound 넣기 직전", "sound 넣음", "녹음 적음", "text 넣기 직전", "text 넣음", "글 적음"]) func 올리는_중에_표시를_켜면_멈추고_올라간_것도_지운다(place: String) async throws {
        let (meeting, there) = try add()
        let (other, _) = try add("다른 회의")
        let phone = phone, mail = PhoneMail(store: phone, mailbox: mailbox), id = meeting.id
        // 표시를 켠 회의에서 그 뒤에 지난 단계
        let after = Mutex<[String]>([]), current = Mutex(0)
        await mail.setStep { step in
            // 회의마다 "sound 넣기 직전"부터 시작한다
            if step == "sound 넣기 직전" { current.withLock { $0 += 1 } }
            let isHeld = !Outbound.allows(meeting)
            if isHeld { after.withLock { $0.append(step) } }
            guard step == place, !isHeld, phone.loadAll()[current.withLock { $0 } - 1].0.id == id else { return }
            try Outbound.mark(id, staysLocal: true) {
                var held = meeting
                held.staysLocal = true
                try phone.save(held, in: there)
            }
        }
        await mail.send(wantsClaude: true)
        #expect(!Outbound.allows(meeting))
        // 켠 뒤에 넣은 것은 다른 회의의 녹음과 글 하나씩뿐이다. 이 회의의 것은 잠깐이라도 들어가지 않는다
        let isFirst = phone.loadAll()[0].0.id == id
        #expect(after.withLock { $0.filter { $0.hasSuffix("넣음") } } == (isFirst ? ["sound 넣음", "text 넣음"] : []))
        // 앱은 표시를 켤 때 거두기도 부른다. 마지막 자리에서 켠 것은 이것이 지운다
        await mail.withdraw(id)
        #expect(Set(letters.compactMap { MailName($0)?.meeting }) == [other.id])
        try await receive()
        #expect(mac.loadAll().map(\.0.id) == [other.id])
        Outbound.mark(id, staysLocal: false) {}
    }

    @Test func 거두기_전에_꺼졌어도_다시_켜면_거둔다() async throws {
        let (meeting, place) = try add()
        await send()
        #expect(letters.count == 2)
        var held = meeting
        held.staysLocal = true
        try phone.save(held, in: place)
        await send()
        #expect(letters.isEmpty)
        #expect(await PhoneMail(store: phone, mailbox: mailbox).states().isEmpty)
    }

    @Test func 맥에서_보기를_끄면_거두고_켜면_다시_보낸다() async throws {
        let (_, place) = try add()
        await send()
        await PhoneMail(store: phone, mailbox: mailbox).withdrawAll()
        #expect(letters.isEmpty)
        await send()
        try await receive()
        try expectSame(place)
    }

    @Test func 회의_폴더_밖을_가리키는_이름은_받지_않는다() async throws {
        let (meeting, _) = try add()
        await send()
        let name = try #require(letters.first { $0.hasSuffix("text") })
        var letter = try mac.decode(Letter.self, from: mailbox.url(name, in: .toMac))
        letter.sounds[0].name = "../../밖.m4a"
        let forged = MailName(meeting.id, letter.revision, .text).file
        try mac.encode(letter, to: mailbox.url(forged, in: .toMac))
        try await receive()
        #expect(mac.loadAll().isEmpty && !FileManager.default.fileExists(atPath: folder.url.appending(path: "밖.m4a").path))
    }

    // MARK: 아이폰으로

    @Test func 맥의_정리가_돌아오고_더_오가지_않는다() async throws {
        let (_, place) = try add()
        await send()
        try await receive()
        try await summarizeOnMac()
        #expect(replies == 1 && runs == 1)
        #expect(try await bringBack() == 1)
        #expect(phone.summary(in: place)?.isByClaude == true && phone.meeting(in: place)?.title == "Claude 제목")
        // 바뀐 정리는 맥에도 가지만, 맥은 다시 정리하지도 돌려보내지도 않는다
        for _ in 0..<4 {
            await send()
            try await receive()
            try await summarizeOnMac()
            try await bringBack()
        }
        #expect(runs == 1 && letters.isEmpty && replies == 0)
        try expectSame(place)
    }

    @Test func 끝낸_할_일과_바꾼_이름과_붙인_제목은_남는다() async throws {
        var (meeting, place) = try add()
        await send()
        try await receive()
        try await summarizeOnMac()
        meeting.names.set("민수", for: .person(1))
        (meeting.title, meeting.titleIsCustom) = ("내가 붙인 제목", true)
        try phone.save(meeting, in: place)
        var mine = try #require(phone.summary(in: place))
        mine = SpeakerRenamer.rename(mine, from: "화자 1", to: "민수")
        mine.actions[0].isDone = true
        try phone.save(mine, in: place)
        #expect(try await bringBack() == 1)
        let now = try #require(phone.summary(in: place))
        #expect(now.isByClaude && now.actions == [.init(text: "안내문 쓰기", owner: "민수", sources: [1], isDone: true)] && now.overview[0].text.hasPrefix("민수가"))
        #expect(phone.meeting(in: place)?.title == "내가 붙인 제목")
        await send()
        try await receive()
        try await summarizeOnMac()
        #expect(runs == 1 && replies == 0)
        try expectSame(place)
    }

    @Test func 돌아오기_전에_이름만_고쳐도_맥은_다시_정리하지_않는다() async throws {
        var (meeting, place) = try add()
        await send()
        try await receive()
        try await summarizeOnMac()
        // 정리가 아이폰에 닿기 전에 고친 판이 먼저 맥에 간다
        meeting.names.set("민수", for: .person(1))
        try phone.save(meeting, in: place)
        await send()
        try await receive()
        try await summarizeOnMac()
        #expect(runs == 1 && mac.summary(in: mac.loadAll()[0].1)?.actions[0].owner == "민수")
        #expect(try await bringBack() == 1)
        #expect(phone.summary(in: place)?.actions[0].owner == "민수")
        await send()
        try await receive()
        try await summarizeOnMac()
        #expect(runs == 1 && replies == 0 && letters.isEmpty)
        try expectSame(place)
    }

    @Test(arguments: [true, false]) func 돌아오기_전에_글이나_정리를_새로_했으면_덮지_않는다(changesText: Bool) async throws {
        let (_, place) = try add()
        await send()
        try await receive()
        try await summarizeOnMac()
        if changesText { try phone.save(phone.transcript(in: place).map { var line = $0; line.text += " 고침"; return line }, in: place) } else { try phone.save(summary("다시 한 것", "gemini-4-hydrogen", at: 1_798_000_500), in: place) }
        let mine = phone.content(in: place)
        #expect(try await bringBack() == 0)
        #expect(phone.content(in: place) == mine && replies == 0)
        // 고친 판을 받은 맥이 그것으로 한 번 더 정리한다
        await send()
        try await receive()
        try await summarizeOnMac(title: "둘째 정리")
        #expect(try await bringBack() == 1)
        #expect(runs == 2 && phone.summary(in: place)?.title == "둘째 정리")
    }

    @Test func 정리가_돌아오는_중에_꺼지거나_두_번_와도_한_번만_쓴다() async throws {
        let (_, place) = try add()
        await send()
        try await receive()
        // 맥이 돌려보내고 적기 전에 꺼졌다. 다시 켜면 정리하지 않고 다시 보내기만 한다
        try await summarizeOnMac(crashes: true)
        #expect(replies == 1)
        let first = try #require(mailbox.names(in: .toPhone).first), data = try Data(contentsOf: mailbox.url(first, in: .toPhone))
        try await summarizeOnMac()
        #expect(runs == 1 && replies == 1)
        // 아이폰이 정리를 바꾸고 우편함에서 지우기 전에 꺼졌다
        #expect(try await bringBack(crashes: true) == 1)
        let mine = phone.content(in: place)
        #expect(replies == 1)
        #expect(try await bringBack() == 0)
        try data.write(to: mailbox.url(first, in: .toPhone))
        #expect(try await bringBack() == 0)
        #expect(phone.content(in: place) == mine && replies == 0)
    }

    @Test func 표시를_켠_회의에는_돌아온_정리를_쓰지_않고_지운_회의의_것은_버린다() async throws {
        let (meeting, place) = try add()
        await send()
        try await receive()
        try await summarizeOnMac()
        var held = meeting
        held.staysLocal = true
        try phone.save(held, in: place)
        #expect(try await bringBack() == 0)
        #expect(phone.summary(in: place)?.isByClaude == false && replies == 0)
    }

    @Test func 맥에서_고친_것에_맞춰_돌려보낸다() async throws {
        let (_, place) = try add()
        await send()
        try await receive()
        let there = mac.loadAll()[0].1
        // 할 일만 끝냈으면 정리는 돌려보내되, 맥의 것은 이제 맥의 것이다
        var checked = try #require(mac.summary(in: there))
        checked.actions[0].isDone = true
        try mac.save(checked, in: there)
        try await summarizeOnMac()
        #expect(replies == 1)
        try await bringBack()
        #expect(phone.summary(in: place)?.isByClaude == true)
        try phone.saveMemo("아이폰에서 고침", in: place)
        await send()
        try await receive()
        #expect(mac.memo(in: there) == "메모" && mac.summary(in: there)?.actions[0].isDone == true)
        // 글을 고쳤으면 근거가 어긋나므로 돌려보내지 않는다
        try add("둘째 회의")
        await send()
        try await receive()
        let second = try #require(mac.loadAll().first { mac.phoneMark(in: $0.1)?.wantsSummary == true }).1
        try mac.save([Segment(id: 1, speaker: .me, start: 0, end: 1, text: "맥에서 고침")], in: second)
        try await summarizeOnMac()
        #expect(replies == 0 && runs == 1)
    }

    @Test func 청하지_않았거나_이미_Claude의_정리면_다시_하지_않는다() async throws {
        try add("청하지 않음")
        await send(wantsClaude: false)
        try add("이미 Claude", model: "claude-opus-5-6")
        await send()
        try await receive()
        try await summarizeOnMac()
        #expect(mac.loadAll().count == 2 && runs == 0 && replies == 0)
    }

    @Test func 정리에_세_번_실패하면_그만둔다() async throws {
        try add()
        await send()
        try await receive()
        let there = mac.loadAll()[0].1, mail = MacMail(store: mac, mailbox: mailbox)
        for _ in 0..<3 {
            #expect(mac.beginPending(in: there))
            try await mail.answer(there)
        }
        #expect(!mac.beginPending(in: there) && replies == 0)
    }
}
