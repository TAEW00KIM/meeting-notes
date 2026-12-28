import Foundation

/// 아이폰에서 온 회의라는 표시. 회의 폴더의 `phone.json`. 회의 자체의 칸을 늘리지 않아 옛 판으로 되돌려도 사라지지 않는다.
public struct PhoneMark: Codable, Sendable, Equatable {
    /// 마지막으로 본 아이폰 쪽 판
    var revision: String
    var order: Double
    /// 받아서 넣었을 때, 또는 받은 뒤 맥이 스스로 정리했을 때의 내용. 지금 내용과 다르면 맥에서 사람이 고친 것이다
    var digest: String
    var body: String
    var words: String
    var sounds: [Sound]
    /// 다시 정리해 돌려보낼 것이 있으면 그 바탕
    var pending: String?
    var tries: Int?
    /// 다시 정리해 돌려보낸 바탕
    var done: String?
    /// 다시 정리할 차례를 기다리거나 정리하는 동안 맥에서 사람이 고쳤다
    var edited: Bool?
    /// 맥에서 고친 회의라 아이폰에서 나중에 고친 것을 쓰지 않았다
    public var keptMine: Bool?

    public var wantsSummary: Bool { pending != nil && (tries ?? 0) < 3 }
}

/// 맥 쪽 우편. 아이폰이 보낸 회의를 받고, Claude로 다시 한 정리를 돌려보낸다.
///
/// 받을 때는 숨김 폴더에 다 만든 뒤 이름 바꾸기 한 번으로 넣는다. 그다음 받았다고 적고, 마지막에 우편함에서 지운다.
/// 어디서 꺼져도 우편함에 남아 있거나 온전히 들어와 있고, 다시 하면 같은 회의인 것을 번호로 안다.
public actor MacMail {
    private let store: MeetingStore
    private let mailbox: Mailbox
    var step: (@Sendable (String) throws -> Void)?

    public init(store: MeetingStore, mailbox: Mailbox) { (self.store, self.mailbox) = (store, mailbox) }

    public nonisolated var isPlain: Bool { mailbox.isPlain }

    func setStep(_ step: (@Sendable (String) throws -> Void)?) { self.step = step }

    /// 넣기만 하면 되게 준비한 회의
    public struct Arrival: Sendable {
        public let meeting: UUID
        /// 숨김 폴더에 만들어 둔 회의 폴더
        let staged: URL
        let name: String
        /// 바꿀 회의. 새 회의면 nil
        let old: MeetingStore.Folder?
        /// 준비할 때 본 맥 쪽 내용
        let seen: String?
        let files: [String]
    }

    /// 온 것을 살펴 버릴 것은 버리고, 넣을 것은 준비한다. 아직 다 내려오지 않은 것은 다음에 본다.
    public func arrivals(skipping busy: Set<UUID> = []) -> [Arrival] {
        store.clearWorkbench()
        let names = mailbox.names(in: .toMac).compactMap(MailName.init)
        let letters = names.filter { $0.kind == .text && !busy.contains($0.meeting) }
        guard !letters.isEmpty else { return [] }
        let mine = Dictionary(store.loadAll().map { ($0.0.id, $0.1) }, uniquingKeysWith: { first, _ in first })
        rememberAll(mine)
        return Dictionary(grouping: letters, by: \.meeting).compactMap { id, names in
            // 고친 판이 앞의 것을 지우기 전에 보면 둘일 수 있다. 하나라도 아직이면 어느 것이 새것인지 모른다
            var read: [(MailName, Letter)] = []
            for name in names {
                guard let letter = open(name) else { return nil }
                read.append((name, letter))
            }
            guard let (name, letter) = read.max(by: { $0.1.order < $1.1.order }) else { return nil }
            let files = names.map(\.file) + letter.sounds.map { MailName(id, $0.hash, .sound).file }
            do { return try prepare(letter, name.file, mine[id], files) } catch { return nil }
        }
    }

    // MARK: 아이폰에서 켠 표시

    /// 받은 뒤 아이폰에서 "이 아이폰에서만"을 켠 회의
    public struct Hold: Sendable {
        public let meeting: UUID
        let file: String
        let order: Double
    }

    /// 받기, 정리하기, 돌려보내기보다 먼저 부른다. 이름만 보므로 내려받지 않았어도 안다.
    public func holds() -> [Hold] {
        mailbox.names(in: .toMac).sorted().compactMap { file in
            guard let name = MailName(file), let order = name.order else { return nil }
            return Hold(meeting: name.meeting, file: file, order: order)
        }
    }

    /// 이 맥의 사본에 표시를 켠 뒤에(사본이 없으면 바로) 부른다. 알림보다 먼저 보낸 글이 늦게 도착해도 받지 않게 적어 둔 다음 지운다.
    public func finish(_ hold: Hold) throws {
        var all = held
        all[hold.meeting.uuidString] = max(all[hold.meeting.uuidString] ?? 0, hold.order)
        // 이 맥에 회의가 하나도 없었으면 저장 폴더도 아직 없다
        try store.prepareRoot()
        try store.encode(all, to: heldFile)
        try step?("표시 적음")
        try mailbox.remove(hold.file, in: .toMac)
    }

    private var heldFile: URL { store.root.appending(path: ".아이폰에서만인 것.json") }
    private var held: [String: Double] { (try? store.decode([String: Double].self, from: heldFile)) ?? [:] }

    private func open(_ name: MailName) -> Letter? {
        guard let copy = try? store.workbench().appending(path: UUID().uuidString), (try? mailbox.fetch(name.file, in: .toMac, to: copy)) == true else { return nil }
        defer { try? FileManager.default.removeItem(at: copy) }
        // 새 판의 아이폰이 보낸 모르는 형식이면 지우지 않고 남겨 둔다. 맥을 새 판으로 바꾸면 받는다
        guard let letter = try? store.decode(Letter.self, from: copy), letter.format == 1, letter.meeting.id == name.meeting, MailName(name.meeting, letter.revision, .text) == name else { return nil }
        return letter
    }

    private func prepare(_ letter: Letter, _ name: String, _ old: MeetingStore.Folder?, _ files: [String]) throws -> Arrival? {
        let id = letter.meeting.id, now = old.flatMap(store.content)
        var mark = old.flatMap(store.phoneMark)
        if let old, let now {
            if mark == nil {
                // 넣은 회의에는 늘 표시가 있다. 표시가 없으면 손으로 옮겨 온 같은 회의이니 건드리지 않는다
                if now.digest == letter.content.digest { try store.save(PhoneMark(letter, now, nil), in: old) }
                return drop(files)
            }
            // 이미 받은 판이거나, 새 판보다 늦게 도착한 옛 판이다
            if let mark, mark.revision == letter.revision || letter.order < mark.order {
                if letter.order > mark.order { try store.save(mark.seen(letter), in: old) }
                return drop(files)
            }
            if let basis = mark?.pending, mark?.edited != true, now.summary?.isByClaude == true, now.body == mark?.body {
                // 다시 정리하고 나서 끝났다고 적기 전이다. 사람이 고친 것이 아니다
                mark?.done = basis
            } else if now.digest != mark?.digest {
                mark = mark?.seen(letter)
                mark?.keptMine = true
                mark?.pending = nil
                if let mark { try store.save(mark, in: old) }
                return drop(files)
            }
        } else if remembered.contains(id.uuidString) {
            // 받은 뒤 맥에서 지운 회의다. 아이폰에서 고쳤다고 되살리지 않는다
            return drop(files)
        } else if letter.order <= held[id.uuidString] ?? 0 {
            // 아이폰에서 거둔 회의의 글이 늦게 도착했다. 표시를 풀고 다시 보낸 글은 순서가 더 뒤다
            return drop(files)
        }
        let staged = MeetingStore.Folder(url: try store.workbench().appending(path: UUID().uuidString, directoryHint: .isDirectory))
        if let old { try FileManager.default.copyItem(at: old.url, to: staged.url) } else { try FileManager.default.createDirectory(at: staged.audio, withIntermediateDirectories: true) }
        for sound in letter.sounds {
            // 이름은 밖에서 온 것이다. 회의 폴더 밖을 가리키면 받지 않는다
            guard !sound.name.isEmpty, !sound.name.hasPrefix("."), !sound.name.contains("/") else { throw CocoaError(.fileReadInvalidFileName) }
            let place = staged.audio.appending(path: sound.name)
            if mark?.sounds.contains(sound) == true, FileManager.default.fileExists(atPath: place.path) { continue }
            try? FileManager.default.removeItem(at: place)
            guard try mailbox.fetch(MailName(id, sound.hash, .sound).file, in: .toMac, to: place) else { try FileManager.default.removeItem(at: staged.url); return nil }
            guard try Digest.of(place) == sound.hash else { throw CocoaError(.fileReadCorruptFile) }
        }
        var meeting = letter.meeting, summary = letter.summary
        // 맥에서 켠 표시는 아이폰의 것으로 풀지 않는다
        if let mine = old.flatMap(store.meeting), mine.staysLocal != false { meeting.staysLocal = true }
        if let mine = now?.summary, mine.isByClaude, mark?.done == letter.content.basis, let names = now?.names {
            // 같은 글을 이미 다시 정리했다. 돌려보낸 것이 아이폰에 닿기 전에 이름이나 메모만 고친 것이니 정리는 맥의 것을 둔다
            var kept = mine.renamed(Set(letter.transcript.map(\.speaker)), from: names, to: meeting.names)
            kept.actions = FinishedActions.carry(from: letter.summary?.actions ?? [], to: kept.actions)
            if !meeting.titleIsCustom, !kept.title.isEmpty { meeting.title = kept.title }
            summary = kept
            // 그 정리와 함께 나온 추측도 맥의 것이다
            meeting.guesses = old.flatMap(store.meeting)?.guesses ?? []
        }
        try store.save(meeting, in: staged)
        try store.save(letter.transcript, in: staged)
        if let summary { try store.save(summary, in: staged) } else { try? FileManager.default.removeItem(at: staged.summary) }
        try store.saveMemo(letter.memo, in: staged)
        try store.writeMarkdown(meeting, in: staged)
        guard let made = store.content(in: staged) else { throw CocoaError(.fileReadCorruptFile) }
        try store.save(PhoneMark(letter, made, mark), in: staged)
        try step?("준비함")
        return Arrival(meeting: id, staged: staged.url, name: letter.folder, old: old, seen: now?.digest, files: files)
    }

    private func drop(_ files: [String]) -> Arrival? {
        for file in files { try? mailbox.remove(file, in: .toMac) }
        return nil
    }

    /// 넣은 뒤에 부른다. 받았다고 적고 우편함에서 지운다.
    public func finish(_ arrival: Arrival) throws {
        remember([arrival.meeting.uuidString])
        try step?("받았다고 적음")
        for file in arrival.files { try mailbox.remove(file, in: .toMac) }
    }

    // MARK: 받은 적이 있는 회의

    private var ledger: URL { store.root.appending(path: ".아이폰에서 받은 것.json") }
    private var remembered: Set<String> { (try? store.decode(Set<String>.self, from: ledger)) ?? [] }

    private func remember(_ ids: [String]) {
        let all = remembered.union(ids)
        if all != remembered { try? store.encode(all.sorted(), to: ledger) }
    }

    /// 넣고 나서 적기 전에 꺼졌던 것도 폴더의 표시를 보고 적는다.
    private func rememberAll(_ mine: [UUID: MeetingStore.Folder]) { remember(mine.filter { store.phoneMark(in: $0.value) != nil }.map(\.key.uuidString)) }

    // MARK: 돌려보내기

    /// 다시 한 정리를 아이폰으로 보낸다. 보낼 것이 없으면 아무것도 하지 않는다.
    public func answer(_ folder: MeetingStore.Folder) throws {
        guard let meeting = store.meeting(in: folder), meeting.status == .ready, var mark = store.phoneMark(in: folder), let basis = mark.pending, let now = store.content(in: folder) else { return }
        guard let summary = now.summary, summary.isByClaude else {
            mark.tries = (mark.tries ?? 0) + 1
            return try store.save(mark, in: folder)
        }
        // 맥에서 글을 고쳤으면 아이폰의 글과 근거가 어긋난다. 할 일이나 이름만 바꿨으면 정리는 그대로 쓸 수 있다
        if Outbound.allows(meeting), now.words == mark.words {
            let reply = Reply(meeting: meeting.id, basis: basis, summary: summary, names: now.names)
            let copy = try store.workbench().appending(path: UUID().uuidString)
            try store.encode(reply, to: copy)
            try mailbox.put(copy, as: MailName(meeting.id, Digest.of(reply), .reply).file, in: .toPhone)
            try step?("돌려보냄")
        }
        let isMine = mark.edited == true || now.body != mark.body
        (mark.pending, mark.tries, mark.edited, mark.done) = (nil, nil, nil, basis)
        // 맥이 스스로 한 정리는 사람이 고친 것이 아니다. 아이폰에서 고치면 계속 새것으로 바꾼다
        if !isMine { mark.digest = now.digest }
        try store.save(mark, in: folder)
    }
}

extension PhoneMark {
    fileprivate func seen(_ letter: Letter) -> PhoneMark {
        var mark = self
        (mark.revision, mark.order) = (letter.revision, letter.order)
        return mark
    }

    fileprivate init(_ letter: Letter, _ made: MeetingContent, _ old: PhoneMark?) {
        let basis = letter.content.basis
        let canSummarize = letter.wantsClaude && !letter.transcript.isEmpty && (letter.summary != nil || letter.meeting.wantsSummary)
        // Claude가 한 정리가 들어 있으면 돌려보낸 것이 되돌아온 것이다. 다시 정리하지 않아 끝없이 주고받지 않는다
        let isNew = canSummarize && letter.summary?.isByClaude != true && made.summary?.isByClaude != true && old?.done != basis
        // 같은 글을 정리해 두고 아직 돌려보내지 못했다
        let isUnsent = canSummarize && old?.pending == basis && made.summary?.isByClaude == true
        self.init(revision: letter.revision, order: letter.order, digest: made.digest, body: made.body, words: made.words, sounds: letter.sounds, pending: isNew || isUnsent ? basis : nil, done: old?.done)
    }
}

extension MeetingStore {
    private func markFile(_ folder: Folder) -> URL { folder.url.appending(path: "phone.json") }
    public func phoneMark(in folder: Folder) -> PhoneMark? { try? decode(PhoneMark.self, from: markFile(folder)) }
    func save(_ mark: PhoneMark, in folder: Folder) throws { try encode(mark, to: markFile(folder)) }

    /// 준비한 회의를 목록에 넣거나 전의 것과 맞바꾼다. 이름 바꾸기 한 번이라 도중에 꺼져도 반쯤 바뀐 회의는 없다.
    /// - Returns: 준비하는 사이 맥에서 고쳤으면 nil. 다음에 다시 살핀다
    public func place(_ arrival: MacMail.Arrival) throws -> Folder? {
        guard let old = arrival.old else {
            let name = arrival.name.replacing("/", with: " ").trimmingPrefix(/\.+/)
            let folder = unused(name.isEmpty ? "아이폰 회의" : String(name))
            try FileManager.default.moveItem(at: arrival.staged, to: folder.url)
            return folder
        }
        guard content(in: old)?.digest == arrival.seen, meeting(in: old)?.status == .ready else { return nil }
        guard renamex_np(arrival.staged.path, old.url.path, UInt32(RENAME_SWAP)) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        // 맞바꾼 옛 것
        try? FileManager.default.removeItem(at: arrival.staged)
        return old
    }

    /// 돌려보낼 정리를 시작하기 전에 부른다. 맥에서 글을 고쳤으면 그만두고, 다른 것을 고쳤으면 그렇다고 적는다.
    /// - Returns: 정리해도 되면 true
    public func beginPending(in folder: Folder) -> Bool {
        guard var mark = phoneMark(in: folder), mark.wantsSummary, let now = content(in: folder) else { return false }
        guard now.words == mark.words else {
            clearPending(in: folder)
            return false
        }
        if now.digest != mark.digest, now.summary?.isByClaude != true, mark.edited != true {
            mark.edited = true
            do { try save(mark, in: folder) } catch { return false }
        }
        return true
    }

    /// 정리해 돌려보내기로 한 것을 그만둔다.
    public func clearPending(in folder: Folder) {
        guard var mark = phoneMark(in: folder), mark.pending != nil else { return }
        (mark.pending, mark.tries, mark.edited) = (nil, nil, nil)
        try? save(mark, in: folder)
    }

    /// 사람이 고쳤다. 정리를 기다리는 동안이면 적어 두어, 맥이 스스로 바꾼 것으로 보지 않게 한다.
    public func noteEdit(in folder: Folder) {
        guard var mark = phoneMark(in: folder), mark.pending != nil, mark.edited != true else { return }
        mark.edited = true
        try? save(mark, in: folder)
    }
}
