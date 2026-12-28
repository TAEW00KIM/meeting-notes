import Foundation
import Testing
@testable import NotetakerKit

/// 두 기기의 우편함이 따로 있고, 그 사이의 iCloud가 끊겼다 이어지고, 파일이 아무 순서로나 오가고, 앱이 아무 데서나 꺼질 때.
@Suite final class SlowCloudTests {
    private let folder: TemporaryFolder
    init() throws { folder = try TemporaryFolder() }

    private struct Crash: Error {}

    /// 정해진 씨앗에서 늘 같은 순서로 나오는 수
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// 기기 하나의 우편함과, iCloud에서 마지막으로 본 것
    private final class Device {
        let box: URL
        var known: Set<String> = []
        init(_ box: URL) { self.box = box }

        var here: Set<String> { Set(((try? FileManager.default.subpathsOfDirectory(atPath: box.path)) ?? []).filter { $0.split(separator: "/").count == 2 }) }

        /// 파일마다 따로 오간다. 이번에 오가지 못한 것은 다음으로 미룬다
        func sync(_ cloud: URL, _ dice: inout Dice, all: Bool) throws {
            let files = FileManager.default
            let there = Set(((try? files.subpathsOfDirectory(atPath: cloud.path)) ?? []).filter { $0.split(separator: "/").count == 2 })
            for name in here.union(there).union(known).sorted().shuffled(using: &dice) where all || Bool.random(using: &dice) {
                let mine = box.appending(path: name), theirs = cloud.appending(path: name)
                for place in [mine, theirs] { try files.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true) }
                switch (here.contains(name), there.contains(name), known.contains(name)) {
                case (true, false, false): try files.copyItem(at: mine, to: theirs); known.insert(name)
                case (false, true, false): try files.copyItem(at: theirs, to: mine); known.insert(name)
                case (false, true, true): try files.removeItem(at: theirs); known.remove(name)
                case (true, false, true): try files.removeItem(at: mine); known.remove(name)
                case (true, true, false): known.insert(name)
                case (false, false, true): known.remove(name)
                default: break
                }
            }
        }
    }

    private func summary(_ model: String, _ seconds: Int) -> MeetingSummary {
        MeetingSummary(title: "정리 \(seconds)", overview: [.init(text: "요약", sources: [1])], decisions: [], actions: [.init(text: "안내문 쓰기", sources: [1])], topics: [], model: model, createdAt: Date(timeIntervalSince1970: 1_798_000_000 + Double(seconds)))
    }

    @Test(arguments: 0..<120) func 어떻게_끊기고_꺼져도_결국_같아지고_멈춘다(seed: Int) async throws {
        var dice = Dice(state: UInt64(seed) &* 7919 &+ 1)
        let cloud = folder.url.appending(path: "cloud"), phoneSide = Device(folder.url.appending(path: "phone-mail")), macSide = Device(folder.url.appending(path: "mac-mail"))
        let phone = MeetingStore(root: folder.url.appending(path: "phone")), mac = MeetingStore(root: folder.url.appending(path: "mac"))
        let outgoing = Mailbox(root: phoneSide.box), incoming = Mailbox(root: macSide.box)
        var clock = 0, runs = 0

        func add(_ number: Int, staysLocal: Bool) throws {
            let meeting = Meeting(title: "회의 \(number)", status: .ready, staysLocal: staysLocal), place = try phone.create(meeting)
            try Data("소리 \(number)".utf8).write(to: place.audio.appending(path: "mic.m4a"))
            try phone.save([Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "글 \(number)")], in: place)
            try phone.save(summary("gemini-4-hydrogen", number), in: place)
        }
        func phoneTurn(crash: String?) async throws {
            let mail = PhoneMail(store: phone, mailbox: outgoing)
            if let crash { await mail.setStep { if $0 == crash { throw Crash() } } }
            for returned in await mail.replies() {
                if let place = phone.loadAll().first(where: { $0.0.id == returned.meeting })?.1 { _ = try phone.apply(returned, in: place) }
                if crash == "정리를 바꾼 뒤" { return }
                await mail.discard(returned)
            }
            await mail.send(wantsClaude: true)
        }
        func macTurn(crash: String?) async throws {
            let mail = MacMail(store: mac, mailbox: incoming)
            for hold in await mail.holds() {
                if let (meeting, place) = mac.loadAll().first(where: { $0.0.id == hold.meeting }) {
                    var marked = meeting
                    marked.staysLocal = true
                    try mac.save(marked, in: place)
                }
                if crash == "표시를 켠 뒤" { return }
                try? await mail.finish(hold)
            }
            if let crash { await mail.setStep { if $0 == crash { throw Crash() } } }
            for arrival in await mail.arrivals() {
                guard try mac.place(arrival) != nil else { continue }
                if crash == "넣은 뒤" { return }
                try? await mail.finish(arrival)
            }
            for (meeting, place) in mac.loadAll() where mac.beginPending(in: place) {
                if mac.summary(in: place)?.isByClaude != true {
                    (clock, runs) = (clock + 1, runs + 1)
                    var meeting = meeting
                    let new = summary("claude-opus-5-6", 1000 + clock)
                    try mac.save(new, in: place)
                    if !meeting.titleIsCustom { meeting.title = new.title }
                    try mac.save(meeting, in: place)
                }
                try? await mail.answer(place)
            }
        }

        for number in 0..<3 { try add(number, staysLocal: number == 2) }
        let held = try #require(phone.loadAll().first { $0.0.staysLocal == true }).0.id
        var edits = 0
        // 절반은 도중에 아이폰에서 한 회의에 표시를 켠다
        let late = seed % 2 == 0 ? try #require(phone.loadAll().first { $0.0.title.hasSuffix("0") || $0.0.id != held }).0.id : nil
        for turn in 0..<25 {
            if turn == 12, let late, let (meeting, place) = phone.loadAll().first(where: { $0.0.id == late }) {
                var marked = meeting
                marked.staysLocal = true
                try phone.save(marked, in: place)
            }
            switch Int.random(in: 0..<8, using: &dice) {
            case 0:
                let (meeting, place) = try #require(phone.loadAll().filter { $0.0.id != held }.sorted { $0.0.id.uuidString < $1.0.id.uuidString }.randomElement(using: &dice))
                edits += 1
                switch edits % 3 {
                case 0: try phone.saveMemo("메모 \(edits)", in: place)
                case 1: try phone.save([Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "고친 글 \(edits)")], in: place)
                default:
                    var renamed = meeting
                    renamed.names.set("이름 \(edits)", for: .person(1))
                    try phone.save(renamed, in: place)
                }
            case 1, 2: try await phoneTurn(crash: Bool.random(using: &dice) ? ["sound 넣음", "녹음 적음", "text 넣음", "글 적음", "정리를 바꾼 뒤"].randomElement(using: &dice) : nil)
            case 3, 4: try await macTurn(crash: Bool.random(using: &dice) ? ["표시를 켠 뒤", "준비함", "넣은 뒤", "받았다고 적음", "돌려보냄"].randomElement(using: &dice) : nil)
            case 5, 6: try phoneSide.sync(cloud, &dice, all: false)
            default: try macSide.sync(cloud, &dice, all: false)
            }
            // 언제 보아도 맥에는 온전한 회의만, 하나씩만 있고, 표시한 회의는 어디에도 없다
            let ids = mac.loadAll().map(\.0.id)
            #expect(Set(ids).count == ids.count && !ids.contains(held))
            for (_, place) in mac.loadAll() { #expect(place.recordings.count == 1 && !mac.transcript(in: place).isEmpty) }
            #expect(!phoneSide.here.union(macSide.here).contains { $0.contains(held.uuidString) })
        }
        // 연결되고 앱을 켜 두면 끝난다
        var before = runs
        for _ in 0..<8 {
            before = runs
            try await phoneTurn(crash: nil)
            try phoneSide.sync(cloud, &dice, all: true)
            try macSide.sync(cloud, &dice, all: true)
            try await macTurn(crash: nil)
            try macSide.sync(cloud, &dice, all: true)
            try phoneSide.sync(cloud, &dice, all: true)
        }
        #expect(runs == before && phoneSide.here.isEmpty && macSide.here.isEmpty)
        // 맥이 받기 전에 표시를 켰으면 사본이 없고, 받은 뒤였으면 사본에도 표시가 있다
        #expect(mac.loadAll().allSatisfy { $0.0.id != late || $0.0.staysLocal == true })
        #expect(mac.loadAll().count { $0.0.id != late } == (late == nil ? 2 : 1))
        for (meeting, place) in phone.loadAll() where meeting.id != held && meeting.id != late {
            let there = try #require(mac.loadAll().first { $0.0.id == meeting.id }).1
            #expect(mac.content(in: there) == phone.content(in: place) && phone.summary(in: place)?.isByClaude == true && mac.phoneMark(in: there)?.keptMine == nil)
        }
    }
}
