import Foundation

/// 아이폰 쪽 우편. 회의를 맥으로 보내고, 맥이 다시 한 정리를 받는다.
///
/// 보낸 것은 장부에 적어 달라졌을 때만 다시 보낸다. 맥이 받으면 우편함에서 지우므로, 장부에 있는데 우편함에 없으면 맥이 받은 것이다.
/// 우편함에 넣은 뒤 장부에 적기 전에 꺼지면 같은 것을 한 번 더 보내고, 맥은 같은 판이면 버린다.
public actor PhoneMail {
    private let store: MeetingStore
    private let mailbox: Mailbox
    private var ledger: [String: Sent]
    /// 시험에서 단계마다 불러 그 자리에서 꺼진 것처럼 멈춘다
    var step: (@Sendable (String) throws -> Void)?

    private struct Sent: Codable, Equatable {
        /// 마지막으로 보낸 글의 판
        var text: String?
        var order: Double?
        /// 이미 보낸 녹음
        var sounds: [Sound] = []
        /// 글을 넣은 적이 있어 맥에 사본이 있을 수 있다. 맥에서 보기를 꺼도 남겨, 나중에 "이 아이폰에서만"을 켜면 맥에 알린다
        var shared: Bool?
        var mayBeOnMac: Bool { shared == true || text != nil }
    }

    public init(store: MeetingStore, mailbox: Mailbox) {
        (self.store, self.mailbox) = (store, mailbox)
        ledger = (try? store.decode([String: Sent].self, from: Self.file(store))) ?? [:]
    }

    func setStep(_ step: (@Sendable (String) throws -> Void)?) { self.step = step }

    private static func file(_ store: MeetingStore) -> URL { store.root.appending(path: ".맥으로 보낸 것.json") }
    private func write() throws { try store.encode(ledger, to: Self.file(store)) }

    // MARK: 보내기

    /// 달라진 회의를 모두 보내고, 보내면 안 되는 회의의 것은 우편함에서 거둔다.
    public func send(wantsClaude: Bool) {
        store.clearWorkbench()
        for (meeting, folder) in store.loadAll() {
            if Outbound.allows(meeting) { try? send(meeting, folder, wantsClaude) } else { withdraw(meeting.id) }
        }
    }

    /// 맥에 보낸 적이 있는 회의에 "이 아이폰에서만"을 켰으면 맥의 사본에도 켜지게 알린다. 회의 번호와 순서만 나가고 글, 제목, 소리는 나가지 않는다.
    /// 넣고 나서 장부에 적으므로, 도중에 꺼지면 한 번 더 알린다. 푸는 것은 알리지 않는다. 맥에서 막아 둔 것은 맥에서만 푼다.
    private func hold(_ id: UUID) throws {
        let key = id.uuidString
        guard let sent = ledger[key], sent.mayBeOnMac else { return }
        let name = MailName.hold(id, order: max(Date.now.timeIntervalSince1970, (sent.order ?? 0) + 1)), empty = try store.workbench().appending(path: UUID().uuidString)
        try Data().write(to: empty)
        try mailbox.put(empty, as: name.file, in: .toMac)
        try step?("표시 알림")
        // 표시를 풀고 다시 보내는 글이 이 알림보다 뒤의 것이 되게 순서를 남긴다
        ledger[key] = Sent(order: name.order)
        try write()
    }

    /// "맥에서 보기"를 꺼 둔 동안에도 부른다.
    public func holdMarked() { for (meeting, _) in store.loadAll() where !Outbound.allows(meeting) { try? hold(meeting.id) } }

    private func send(_ meeting: Meeting, _ folder: MeetingStore.Folder, _ wantsClaude: Bool) throws {
        guard meeting.status == .ready else { return }
        let id = meeting.id, key = id.uuidString
        var sounds: [Sound] = []
        for recording in folder.recordings {
            let name = recording.url.lastPathComponent, size = MeetingStore.Received.size(recording.url)
            // 끝난 회의의 녹음은 바뀌지 않는다. 보낸 적이 있으면 다시 재지 않는다
            if let known = ledger[key]?.sounds.first(where: { $0.name == name && $0.size == size }) { sounds.append(known) } else {
                sounds.append(Sound(name: name, size: size, hash: try Digest.of(recording.url)))
            }
        }
        let letter = Letter(
            folder: folder.url.lastPathComponent, meeting: meeting, transcript: store.transcript(in: folder), summary: store.summary(in: folder), memo: store.memo(in: folder),
            sounds: sounds, wantsClaude: wantsClaude, order: max(Date.now.timeIntervalSince1970, (ledger[key]?.order ?? 0) + 1)
        )
        let revision = letter.revision
        guard ledger[key]?.text != revision else { return }
        for sound in sounds where ledger[key]?.sounds.contains(sound) != true {
            let copy = try store.workbench().appending(path: UUID().uuidString)
            try FileManager.default.copyItem(at: folder.audio.appending(path: sound.name), to: copy)
            try put(copy, MailName(id, sound.hash, .sound), of: meeting)
            ledger[key, default: Sent()].sounds.append(sound)
            try write()
            try step?("녹음 적음")
        }
        // 넣은 뒤 적기 전에 꺼져도 다음 것이 더 크게, 먼저 적는다
        ledger[key, default: Sent()].order = letter.order
        ledger[key]?.shared = true
        try write()
        let copy = try store.workbench().appending(path: UUID().uuidString)
        try store.encode(letter, to: copy)
        let name = MailName(id, revision, .text)
        try put(copy, name, of: meeting)
        ledger[key, default: Sent()].text = revision
        try write()
        try step?("글 적음")
        for old in mailbox.names(in: .toMac).compactMap(MailName.init) where old.meeting == id && old.kind == .text && old != name { try mailbox.remove(old.file, in: .toMac) }
    }

    /// 회의가 아이폰 밖으로 나가는 곳은 여기뿐이다. 넣기 직전에 Google로 보낼 때와 같은 문을 지난다.
    private func put(_ file: URL, _ name: MailName, of meeting: Meeting) throws {
        try step?("\(name.kind.rawValue) 넣기 직전")
        do { try Outbound.check(meeting) } catch {
            try? FileManager.default.removeItem(at: file)
            withdraw(meeting.id)
            throw error
        }
        try mailbox.put(file, as: name.file, in: .toMac)
        try step?("\(name.kind.rawValue) 넣음")
        // 넣는 사이에 표시를 켰으면 바로 거둔다
        if !Outbound.allows(meeting) {
            withdraw(meeting.id)
            throw LocalOnly()
        }
    }

    /// "이 아이폰에서만"을 켠 회의의 것을 우편함에서 모두 지우고, 맥이 받았을 수 있으면 알린다. 표시를 풀면 처음부터 다시 보낸다.
    public func withdraw(_ id: UUID) {
        for box in Mailbox.Box.allCases {
            for name in mailbox.names(in: box) { if let mail = MailName(name), mail.meeting == id, mail.kind != .hold { try? mailbox.remove(name, in: box) } }
        }
        // 알리지 못했으면 장부를 남겨 다음에 다시 한다
        do { try hold(id) } catch { return }
        // 글은 보내지 못하고 녹음만 넣었던 것
        if ledger[id.uuidString]?.sounds.isEmpty == false, ledger.removeValue(forKey: id.uuidString) != nil { try? write() }
    }

    /// "맥에서 보기"를 껐다. 맥이 아직 받지 않은 것을 모두 거둔다.
    public func withdrawAll() {
        for box in Mailbox.Box.allCases { for name in mailbox.names(in: box) where MailName(name)?.kind != .hold { try? mailbox.remove(name, in: box) } }
        let left = ledger.filter { $0.value.mayBeOnMac || $0.value.order != nil }.mapValues { Sent(order: $0.order, shared: $0.mayBeOnMac ? true : nil) }
        guard left != ledger else { return }
        ledger = left
        try? write()
    }

    // MARK: 상태

    public enum State: Sendable, Equatable { case notSent, uploading, failed(Mailbox.Problem), waitingForMac, received }

    public func states() -> [UUID: State] {
        let left = Dictionary(grouping: mailbox.names(in: .toMac).compactMap(MailName.init).filter { $0.kind != .hold }, by: \.meeting)
        return Dictionary(uniqueKeysWithValues: ledger.compactMap { key, sent -> (UUID, State)? in
            guard let id = UUID(uuidString: key) else { return nil }
            guard sent.text != nil else { return sent.sounds.isEmpty ? nil : (id, .notSent) }
            guard let files = left[id] else { return (id, .received) }
            let uploads = files.map { mailbox.upload($0.file, in: .toMac) }
            for case .failed(let problem) in uploads { return (id, .failed(problem)) }
            return (id, uploads.contains(.waiting) ? .uploading : .waitingForMac)
        })
    }

    // MARK: 받기

    /// 맥이 돌려보낸 정리
    public struct Returned: Sendable {
        public let meeting: UUID
        let name: String
        let reply: Reply
    }

    public func replies() -> [Returned] {
        mailbox.names(in: .toPhone).sorted().compactMap { name in
            guard let parsed = MailName(name), parsed.kind == .reply else { return nil }
            guard let copy = try? store.workbench().appending(path: UUID().uuidString), (try? mailbox.fetch(name, in: .toPhone, to: copy)) == true else { return nil }
            defer { try? FileManager.default.removeItem(at: copy) }
            guard let reply = try? store.decode(Reply.self, from: copy), reply.format == 1, reply.meeting == parsed.meeting else {
                discard(name)
                return nil
            }
            return Returned(meeting: reply.meeting, name: name, reply: reply)
        }
    }

    /// 다 쓴 정리를 우편함에서 지운다.
    public func discard(_ returned: Returned) { discard(returned.name) }
    private func discard(_ name: String) { try? mailbox.remove(name, in: .toPhone) }
}

extension MeetingStore {
    /// 맥이 다시 한 정리로 바꾼다. 그사이 글이나 정리가 바뀌었거나 이 아이폰에서만으로 바꿨으면 쓰지 않는다.
    ///
    /// 끝낸 할 일과 바꾼 이름은 남긴다. 제목을 먼저 적고 정리를 나중에 적어, 도중에 꺼지면 처음부터 다시 한다. 정리까지 적은 뒤에는 같은 것이 또 와도 바탕이 달라 쓰지 않는다.
    /// - Returns: 바꿨으면 true
    public func apply(_ returned: PhoneMail.Returned, in folder: Folder) throws -> Bool {
        guard var meeting = meeting(in: folder), let now = content(in: folder), meeting.id == returned.meeting, meeting.status == .ready, Outbound.allows(meeting), now.basis == returned.reply.basis else { return false }
        var summary = returned.reply.summary.renamed(Set(now.transcript.map(\.speaker)), from: returned.reply.names, to: meeting.names)
        summary.actions = FinishedActions.carry(from: now.summary?.actions ?? [], to: summary.actions)
        if !meeting.titleIsCustom, !summary.title.isEmpty { meeting.title = summary.title }
        // 정리하지 못한 까닭이 남아 있었으면 이제 맞지 않는다. 글이 없는 회의에는 정리가 오지 않는다
        meeting.problem = nil
        try save(meeting, in: folder)
        try save(summary, in: folder)
        try writeMarkdown(meeting, in: folder)
        return true
    }
}
