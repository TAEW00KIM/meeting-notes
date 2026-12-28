import Foundation

/// 회의마다 폴더 하나. 폴더가 원본이고 따로 데이터베이스를 두지 않는다.
public struct MeetingStore: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    /// 시험할 때는 NOTETAKER_HOME으로 다른 폴더를 쓴다.
    public static var standard: MeetingStore {
        #if DEBUG || !os(iOS)
        if let path = ProcessInfo.processInfo.environment["NOTETAKER_HOME"], !path.isEmpty {
            return MeetingStore(root: URL(filePath: path, directoryHint: .isDirectory))
        }
        #endif
        #if os(iOS)
        // 잠긴 채 녹음해도 쓸 수 있다(기본 보호 등급은 켠 뒤 한 번 잠금을 풀면 열린다)
        return MeetingStore(root: URL.applicationSupportDirectory.appending(path: "회의노트 자료", directoryHint: .isDirectory))
        #else
        return MeetingStore(root: URL.homeDirectory.appending(path: "회의노트 자료", directoryHint: .isDirectory))
        #endif
    }

    public struct Folder: Sendable, Equatable {
        public let url: URL

        public init(url: URL) { self.url = url }

        public var chunks: URL { url.appending(path: "chunks", directoryHint: .isDirectory) }
        public var audio: URL { url.appending(path: "audio", directoryHint: .isDirectory) }
        public var markdown: URL { url.appending(path: "회의록.md") }
        var meeting: URL { url.appending(path: "meeting.json") }
        var transcript: URL { url.appending(path: "transcript.json") }
        var summary: URL { url.appending(path: "summary.json") }
        var memo: URL { url.appending(path: "memo.md") }
        /// 처리를 마치기 전까지만 있는, Google에서 받아 둔 받아쓰기 답
        var received: URL { url.appending(path: "received.json") }

        /// 들을 수 있는 소리 파일과 그 말한 쪽
        public var recordings: [(url: URL, speaker: Speaker)] {
            let files = (try? FileManager.default.contentsOfDirectory(at: audio, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            return files
                .filter { !$0.lastPathComponent.contains(".partial.") }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .map { ($0, Track(rawValue: $0.deletingPathExtension().lastPathComponent)?.speaker ?? .unknown) }
        }
    }

    // MARK: 만들기와 지우기

    /// 저장 폴더를 만들고 나만 읽게 한다. 홈 폴더를 다른 계정도 볼 수 있는 맥에서 보통 폴더로 만들면 녹음과 글까지 보인다.
    func prepareRoot() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        closeToOthers()
    }

    /// 예전 판이 만든 폴더도 나만 읽게 바꾼다. 아직 없으면 아무것도 하지 않는다.
    public func closeToOthers() {
        #if os(macOS)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        #endif
    }

    public func create(_ meeting: Meeting) throws -> Folder {
        try prepareRoot()
        let folder = unused(Self.name(for: meeting))
        try FileManager.default.createDirectory(at: folder.audio, withIntermediateDirectories: true)
        try save(meeting, in: folder)
        return folder
    }

    /// 시각과 제목으로 지은 폴더 이름
    static func name(for meeting: Meeting) -> String {
        let stamp = meeting.startedAt.formatted(
            Date.VerbatimFormatStyle(format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)", timeZone: .current, calendar: .current)
        )
        let title = meeting.title.map { "/:\\".contains($0) || $0.isNewline ? " " : $0 }
        return "\(stamp) \(String(title).prefix(60))".trimmingCharacters(in: .whitespaces)
    }

    /// 저장 폴더에 아직 없는 이름. 있으면 번호를 붙인다.
    func unused(_ name: String) -> Folder {
        var folder = Folder(url: root.appending(path: name, directoryHint: .isDirectory))
        var copy = 2
        while FileManager.default.fileExists(atPath: folder.url.path) {
            folder = Folder(url: root.appending(path: "\(name) \(copy)", directoryHint: .isDirectory))
            copy += 1
        }
        return folder
    }

    /// 가져온 원본을 회의 폴더로 복사한다. 같은 디스크면 APFS가 공간을 더 쓰지 않는다.
    public func importFile(_ file: URL, wantsSummary: Bool, people: Int? = nil, attendees: Attendees = Attendees(), staysLocal: Bool? = nil) throws -> (Meeting, Folder) {
        let created = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now
        let meeting = Meeting(
            title: file.deletingPathExtension().lastPathComponent, startedAt: created,
            importedFrom: file.lastPathComponent, wantsSummary: wantsSummary, people: people, attendees: attendees, staysLocal: staysLocal
        )
        let folder = try create(meeting)
        // 원본 이름이 mic이나 system이어도 말한 쪽을 잘못 붙이지 않게 이름을 바꾼다
        try FileManager.default.copyItem(at: file, to: folder.audio.appending(path: "source.\(file.pathExtension)"))
        return (meeting, folder)
    }

    /// 아이폰에는 휴지통이 없어 바로 지운다. 아이폰에서 사용자가 삭제한 회의는 `moveToDeleted`로 옮긴다.
    public func moveToTrash(_ folder: Folder) throws {
        #if os(iOS)
        try FileManager.default.removeItem(at: folder.url)
        #else
        try FileManager.default.trashItem(at: folder.url, resultingItemURL: nil)
        #endif
    }

    // MARK: 읽기

    public func loadAll() -> [(Meeting, Folder)] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return folders.compactMap { url in
            let folder = Folder(url: url)
            return meeting(in: folder).map { ($0, folder) }
        }
        .sorted { $0.0.startedAt > $1.0.startedAt }
    }

    public func meeting(in folder: Folder) -> Meeting? { try? decode(Meeting.self, from: folder.meeting) }
    public func transcript(in folder: Folder) -> [Segment] { (try? decode([Segment].self, from: folder.transcript)) ?? [] }
    public func summary(in folder: Folder) -> MeetingSummary? { try? decode(MeetingSummary.self, from: folder.summary) }
    public func memo(in folder: Folder) -> String { (try? String(contentsOf: folder.memo, encoding: .utf8)) ?? "" }

    // MARK: 쓰기

    public func save(_ meeting: Meeting, in folder: Folder) throws { try encode(meeting, to: folder.meeting) }
    public func save(_ transcript: [Segment], in folder: Folder) throws { try encode(transcript, to: folder.transcript) }
    public func save(_ summary: MeetingSummary, in folder: Folder) throws { try encode(summary, to: folder.summary) }
    public func saveMemo(_ memo: String, in folder: Folder) throws { try Data(memo.utf8).write(to: folder.memo, options: .atomic) }

    /// 사람이 읽는 회의록.md를 지금 내용으로 다시 쓴다.
    public func writeMarkdown(_ meeting: Meeting, in folder: Folder) throws {
        let text = Markdown.document(meeting, summary: summary(in: folder), memo: memo(in: folder), transcript: transcript(in: folder))
        try Data(text.utf8).write(to: folder.markdown, options: .atomic)
    }

    // MARK: 받아 둔 답

    /// 녹음 하나를 보내 받은 답. 처리하다 앱이 꺼져도 같은 녹음을 다시 보내지 않게 한다.
    struct Received: Codable {
        let file: String
        let size: Int
        let terms: [String]
        let words: [TimedWord]
        let duration: Double

        func isFor(_ url: URL, _ glossary: Glossary) -> Bool { file == url.lastPathComponent && size == Self.size(url) && terms == glossary.terms.map(\.written) }
        static func size(_ url: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0 }
    }

    func received(in folder: Folder) -> [Received] { (try? decode([Received].self, from: folder.received)) ?? [] }

    func keep(_ words: [TimedWord], _ duration: Double, of url: URL, _ glossary: Glossary, in folder: Folder) {
        let answer = Received(file: url.lastPathComponent, size: Received.size(url), terms: glossary.terms.map(\.written), words: words, duration: duration)
        try? encode(received(in: folder).filter { $0.file != answer.file } + [answer], to: folder.received)
    }

    func forgetReceived(in folder: Folder) { try? FileManager.default.removeItem(at: folder.received) }

    // MARK: 용어 사전

    private var glossaryFile: URL { root.appending(path: "용어 사전.txt") }
    public var glossaryText: String { (try? String(contentsOf: glossaryFile, encoding: .utf8)) ?? "" }
    public var glossary: Glossary { Glossary(text: glossaryText) }

    public func saveGlossary(_ text: String) throws {
        try prepareRoot()
        try Data(text.utf8).write(to: glossaryFile, options: .atomic)
    }

    func decode<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: Data(contentsOf: url))
    }

    func encode(_ value: some Encodable, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
