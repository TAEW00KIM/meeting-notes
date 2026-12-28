import CryptoKit
import Foundation

/// 회의에서 사람이 보고 고치는 것. 두 기기의 회의가 같은지는 이것으로 견준다.
struct MeetingContent: Codable, Equatable {
    var title: String
    var titleIsCustom: Bool
    var names: SpeakerNames
    var transcript: [Segment]
    var summary: MeetingSummary?
    var memo: String

    init(_ meeting: Meeting, _ transcript: [Segment], _ summary: MeetingSummary?, _ memo: String) {
        (title, titleIsCustom, names) = (meeting.title, meeting.titleIsCustom, meeting.names)
        (self.transcript, self.summary, self.memo) = (transcript, summary, memo)
    }

    var digest: String { Digest.of(self) }
    /// 정리를 뺀 것. 제목은 정리가 짓기도 하므로 사람이 지은 것만 본다
    var body: String { Digest.of(Body(title: titleIsCustom ? title : "", names: names, transcript: transcript, memo: memo)) }
    var words: String { Digest.of(transcript) }
    /// 어떤 글과 어떤 정리를 놓고 다시 정리했는지. 그사이 어느 쪽이든 바뀌었으면 돌아온 정리를 쓰지 않는다
    var basis: String { Digest.of(Basis(transcript: transcript, made: summary.map { Int($0.createdAt.timeIntervalSince1970) }, model: summary?.model)) }

    private struct Body: Encodable { let title: String, names: SpeakerNames, transcript: [Segment], memo: String }
    private struct Basis: Encodable { let transcript: [Segment], made: Int?, model: String? }
}

enum Digest {
    static func of(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .iso8601
        return text(SHA256.hash(data: (try? encoder.encode(value)) ?? Data()))
    }

    /// 큰 녹음도 메모리에 다 올리지 않고 잰다.
    static func of(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let part = try handle.read(upToCount: 1 << 20), !part.isEmpty { hash.update(data: part) }
        return text(hash.finalize())
    }

    private static func text(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }
}

struct Sound: Codable, Equatable {
    /// `audio` 폴더 안의 이름
    var name: String
    var size: Int
    var hash: String
}

/// 아이폰이 맥에 보내는 회의의 글. 녹음은 따로 한 번만 보낸다. 글을 고칠 때마다 녹음까지 다시 올리지 않는다.
struct Letter: Codable {
    var format = 1
    var folder: String
    var meeting: Meeting
    var transcript: [Segment]
    var summary: MeetingSummary?
    var memo: String
    var sounds: [Sound]
    /// 맥의 Claude로 다시 정리해 달라는 것
    var wantsClaude: Bool
    /// 같은 회의의 편지끼리 앞뒤를 가리는 수. 보낸 시각(초)이고, 시계가 뒤로 가도 앞의 것보다 늘 크다
    var order: Double

    var content: MeetingContent { MeetingContent(meeting, transcript, summary, memo) }
    var revision: String { Digest.of([content.digest] + sounds.map(\.hash)) }
}

/// 맥이 아이폰에 돌려보내는 정리
struct Reply: Codable {
    var format = 1
    var meeting: UUID
    var basis: String
    var summary: MeetingSummary
    /// 이 정리에 쓰인 이름. 그사이 아이폰에서 이름을 바꿨으면 맞춰 바꾼다
    var names: SpeakerNames
}

/// 우편함의 파일 이름: 회의 번호, 내용의 지문, 종류. 회의의 제목은 이름에 넣지 않는다.
///
/// `hold`는 이미 보낸 회의에 아이폰에서 "이 아이폰에서만"을 켰다는 알림이다. 파일은 비어 있고, 지문 자리에 `Letter.order`와 견줄 순서만 적는다.
/// 이름이 전부라 맥은 내려받기를 기다리지 않고 바로 막는다.
struct MailName: Hashable {
    enum Kind: String { case text, sound, reply, hold }

    let meeting: UUID
    let hash: String
    let kind: Kind

    init(_ meeting: UUID, _ hash: String, _ kind: Kind) {
        (self.meeting, self.hash, self.kind) = (meeting, String(hash.prefix(20)), kind)
    }

    init?(_ name: String) {
        let parts = name.split(separator: ".").map(String.init)
        guard parts.count == 3, let meeting = UUID(uuidString: parts[0]), let kind = Kind(rawValue: parts[2]) else { return nil }
        self.init(meeting, parts[1], kind)
    }

    static func hold(_ meeting: UUID, order: Double) -> MailName { MailName(meeting, String(Int(order.rounded(.up))), .hold) }
    var order: Double? { kind == .hold ? Double(hash) : nil }

    var file: String { "\(meeting.uuidString).\(hash).\(kind.rawValue)" }
}

extension MeetingSummary {
    public var isByClaude: Bool { model.hasPrefix("claude") }
}

extension MeetingStore {
    func content(in folder: Folder) -> MeetingContent? { meeting(in: folder).map { MeetingContent($0, transcript(in: folder), summary(in: folder), memo(in: folder)) } }

    /// 우편함에 넣거나 꺼낼 것을 잠깐 두는 곳. 숨김 폴더라 목록에 나오지 않는다
    func workbench() throws -> URL {
        try prepareRoot()
        let folder = root.appending(path: ".주고받는 중", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func clearWorkbench() { try? FileManager.default.removeItem(at: root.appending(path: ".주고받는 중")) }
}
