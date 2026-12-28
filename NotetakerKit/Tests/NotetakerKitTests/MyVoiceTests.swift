import Foundation
import Testing
@testable import NotetakerKit

@Suite(.serialized) final class MyVoiceTests {
    private let folder: TemporaryFolder
    private let store: MeetingStore
    private let voice: MyVoiceStore
    /// 어디에 새어 나가면 찾을 수 있는 값
    private let mark: Float = 0.7391284

    init() throws {
        folder = try TemporaryFolder()
        store = MeetingStore(root: folder.url.appending(path: "home", directoryHint: .isDirectory))
        voice = MyVoiceStore(folder: folder.url.appending(path: "home.voice", directoryHint: .isDirectory))
    }

    private func sample(_ source: MyVoice.Source = .reading, _ vector: [Float]? = nil, at seconds: Double = 0) -> MyVoice.Sample {
        MyVoice.Sample(source: source, date: Date(timeIntervalSince1970: seconds), vector: vector ?? [mark, 0.5, 0.45])
    }

    /// 폴더 아래의 모든 파일에서 특징값을 찾는다
    private func leaks(in url: URL) throws -> [String] {
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey])?.compactMap { $0 as? URL } ?? []
        return try files.filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }.filter { file in
            let data = try Data(contentsOf: file)
            return data.range(of: Data("0.7391".utf8)) != nil || data.range(of: withUnsafeBytes(of: mark) { Data($0) }) != nil || data.range(of: Data("vector".utf8)) != nil
        }.map(\.lastPathComponent)
    }

    // MARK: 저장

    @Test func 처음에는_꺼져_있고_아무것도_저장하지_않는다() async {
        #expect(!voice.load().isOn && !voice.load().isReady)
        #expect(await OwnerFinder(store: voice).owner(of: [TimedWord("말", start: 0, end: 20, speaker: .person(1))], in: folder.url.appending(path: "없는 파일")).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: voice.folder.path))
    }

    @Test func 저장한_파일은_백업에서_빠지고_나만_읽을_수_있다() throws {
        // 덮어쓸 때마다 새 파일이 되므로 여러 번 저장한 뒤에 본다
        try voice.setOn(true)
        for _ in 0..<3 { try voice.add(sample()) }
        let file = voice.folder.appending(path: "my-voice.json")
        for url in [voice.folder, file] { #expect(try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true) }
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: voice.folder.path) == ["my-voice.json"])
        #expect(try leaks(in: voice.folder) == ["my-voice.json"], "찾는 방법이 맞는지 본다")
    }

    @Test func 지우면_파일까지_없어지고_다시_꺼진다() throws {
        try voice.setOn(true)
        try voice.add(sample())
        #expect(voice.load().isReady)
        try voice.remove()
        #expect(!FileManager.default.fileExists(atPath: voice.folder.path))
        #expect(!voice.load().isOn && !voice.load().isReady)
        try voice.remove()
    }

    @Test func 끄면_등록한_목소리가_남아도_견주지_않는다() async throws {
        try voice.add(sample())
        #expect(voice.load().isReady && !voice.load().isOn)
        #expect(await OwnerFinder(store: voice).owner(of: [TimedWord("말", start: 0, end: 20, speaker: .person(1))], in: folder.url).isEmpty)
    }

    @Test func 다섯_개까지만_두고_읽은_것은_남긴다() throws {
        try voice.add(sample(.reading, at: 1))
        for index in 2...8 { try voice.add(sample(.meeting, at: Double(index))) }
        #expect(voice.load().samples.map(\.date.timeIntervalSince1970) == [1, 5, 6, 7, 8])
    }

    @Test func 모델이_바뀌면_옛_목소리로_견주지_않는다() throws {
        var old = MyVoice()
        old.add(sample())
        old.model = "옛 모델"
        #expect(!old.isReady)
        old.add(sample(at: 9))
        #expect(old.isReady && old.samples.count == 1)
    }

    // MARK: 밖으로 나가지 않는다

    @Test func 회의_폴더와_우편함과_정리_요청에_들어가지_않는다() async throws {
        try voice.setOn(true)
        try voice.add(sample())
        let meeting = Meeting(title: "회의", duration: 60, status: .ready, staysLocal: false), place = try store.create(meeting)
        try Data(repeating: 7, count: 5000).write(to: place.audio.appending(path: "mic.m4a"))
        let transcript = [Segment(id: 1, speaker: .person(1), start: 0, end: 1, text: "안내문을 쓰겠습니다"), Segment(id: 2, speaker: .person(2), start: 1, end: 2, text: "네")]
        try store.save(transcript, in: place)
        try store.writeMarkdown(meeting, in: place)

        let mailbox = Mailbox(root: folder.url.appending(path: "mail", directoryHint: .isDirectory)), mac = MeetingStore(root: folder.url.appending(path: "mac", directoryHint: .isDirectory))
        await PhoneMail(store: store, mailbox: mailbox).send(wantsClaude: true)
        let sent = mailbox.names(in: .toMac)
        #expect(!sent.isEmpty)
        #expect(try leaks(in: mailbox.root).isEmpty)
        // 우편함의 봉투를 맥에서 푼 뒤에도 본다
        for arrival in await MacMail(store: mac, mailbox: mailbox).arrivals() { _ = try mac.place(arrival) }
        #expect(mac.loadAll().count == 1)
        #expect(try leaks(in: mac.root).isEmpty)
        #expect(try leaks(in: store.root).isEmpty)

        var names = SpeakerNames()
        names.findMe(.person(1))
        let prompt = Prompt.meeting(SummaryRequest(transcript: transcript, memo: "", glossary: Glossary(), date: .now, names: names))
        #expect(prompt.contains("나") && !prompt.contains("0.7391"))
        // 회의 목록에도 회의로 보이지 않는다
        #expect(store.loadAll().count == 1 && !voice.folder.path.hasPrefix(store.root.path + "/"))
    }

    // MARK: 찾기

    @Test(arguments: [
        ([0.1, 0.6], [1]), ([0.6, 0.15], [2]), ([0.1], [1]), ([0.25, 0.4], [1]),
        // 내 말이 둘로 갈렸다
        ([0.1, 0.6, 0.15], [1, 3]), ([0.1, 0.15, 0.22], [1]),
        // 아무도 가깝지 않거나, 둘 다 비슷하게 가까우면 나로 적지 않는다
        ([0.5, 0.6], []), ([0.22, 0.25], []), ([0.15, 0.22], []), ([0.15, 0.18, 0.22], []), ([], []),
    ] as [([Double], [Int])]) func 확실할_때만_나로_본다(distances: [Double], expected: [Int]) {
        let speakers = Dictionary(uniqueKeysWithValues: distances.enumerated().map { (Speaker.person($0.offset + 1), $0.element) })
        #expect(OwnerFinder.pick(speakers) == expected.map(Speaker.person))
        // 여러 번 등록했으면 더 좁게 본다
        #expect(OwnerFinder.pick([.person(1): 0.27, .person(2): 0.6], near: OwnerFinder.near(samples: 2)).isEmpty)
    }

    @Test func 조금_말한_사람과_화상_상대는_견주지_않는다() {
        let words = [
            TimedWord("길게", start: 0, end: 9, speaker: .person(1)), TimedWord("네", start: 9, end: 9.5, speaker: .person(2)),
            TimedWord("짧게", start: 10, end: 13, speaker: .person(3)), TimedWord("상대", start: 20, end: 40, speaker: .remote(1)),
        ]
        #expect(Set(OwnerFinder.voices(words).keys) == [.person(1)])
    }

    @Test func 사용자가_고른_이름은_바꾸지_않는다() {
        var names = SpeakerNames()
        names.set("나", for: .person(2))
        names.findMe(.person(1))
        #expect(names.owner == .person(2) && names.label(.person(1)) == "화자 1")
        names = SpeakerNames([.person(1): "정하린"])
        names.findMe(.person(1))
        #expect(names.owner == nil && names.label(.person(1)) == "정하린")
    }

    // MARK: 처리하는 길

    private struct Ear: SpeechRecognizer {
        let engine = SpeechEngine.apple
        func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
            ([TimedWord(" 안내문을 쓰겠습니다.", start: 0, end: 4, speaker: speaker), TimedWord(" 네 좋습니다.", start: 5, end: 9, speaker: speaker)], 9)
        }
    }

    private struct Two: SpeakerSeparator {
        func turns(in url: URL, people: Int?, words: [TimedWord]) async throws -> [SpeakerTurn] { [.init(speaker: 1, start: 0, end: 4.5), .init(speaker: 2, start: 4.5, end: 9)] }
    }

    private struct Second: OwnerFinding {
        func owner(of words: [TimedWord], in url: URL) async -> [Speaker] { [words[words.count - 1].speaker] }
    }

    private struct Everyone: OwnerFinding {
        func owner(of words: [TimedWord], in url: URL) async -> [Speaker] { Array(Set(words.map(\.speaker))).sorted { $0.rawValue < $1.rawValue } }
    }

    @Test func 둘로_갈린_내_말은_한_사람으로_되돌린다() async throws {
        let meeting = Meeting(title: "메모", wantsSummary: false, staysLocal: true), place = try store.create(meeting)
        try Data([0]).write(to: place.audio.appending(path: "mic.m4a"))
        let done = await MeetingProcessor(store: store, separator: Two(), owner: Everyone(), engines: SpeechEngines(local: [Ear()])).process(meeting, in: place, provider: nil)
        // 혼자 말한 회의와 같아진다
        #expect(Set(store.transcript(in: place).map(\.speaker)) == [.me] && done.names == SpeakerNames())
    }

    @Test func 번호를_다시_매겨도_나는_같은_사람이다() {
        let remote = Segment(speaker: .other, start: 0, end: 4, text: "쿼리를 고치고 캐시를 앞에 두겠습니다.")
        let echo = Segment(speaker: .person(1), start: 0.2, end: 4.2, text: "쿼리를 고치고 캐시를 앞에 두겠습니다")
        let mine = Segment(speaker: .person(2), start: 5, end: 8, text: "그러면 제가 문서를 쓰겠습니다"), friend = Segment(speaker: .person(3), start: 9, end: 12, text: "저는 시험을 돌리겠습니다")
        // 새어 든 사람이 빠져 뒷사람의 번호가 당겨진다
        let (result, owner) = TranscriptAssembler.assemble([[echo, mine, friend], [remote]], glossary: Glossary(), owner: .person(2))
        #expect(owner != nil && result.filter { $0.speaker == owner }.map(\.text) == [mine.text])
        // 갈린 둘 가운데 뒤에 나온 번호로 합쳤다
        let first = Segment(speaker: .person(3), start: 0, end: 4, text: "제가 시작하겠습니다"), other = Segment(speaker: .person(2), start: 5, end: 8, text: "네 듣고 있습니다")
        let merged = TranscriptAssembler.assemble([[first, other]], glossary: Glossary(), owner: .person(3))
        #expect(merged.1 == .person(1) && merged.0.map(\.speaker) == [.person(1), .person(2)])
    }

    @Test func 찾은_사람은_나로_적히고_회의록에도_그렇게_나온다() async throws {
        let meeting = Meeting(title: "회의", wantsSummary: false, staysLocal: true), place = try store.create(meeting)
        try Data([0]).write(to: place.audio.appending(path: "mic.m4a"))
        for (finder, label) in [(Second() as any OwnerFinding, "나"), (OwnerFinder(store: voice), "화자 2")] {
            let done = await MeetingProcessor(store: store, separator: Two(), owner: finder, engines: SpeechEngines(local: [Ear()])).process(meeting, in: place, provider: nil, redo: true)
            #expect(done.problem == nil && done.names.label(.person(2)) == label && done.names.label(.person(1)) == "화자 1")
            #expect(try String(contentsOf: place.markdown, encoding: .utf8).contains(label))
        }
    }

    // MARK: 등록

    @Test func 짧게_말했거나_화상_상대면_등록하지_않는다() async throws {
        let place = try store.create(Meeting(title: "회의"))
        try Data([0]).write(to: place.audio.appending(path: "mic.m4a"))
        let transcript = [Segment(id: 1, speaker: .person(1), start: 0, end: 3, text: "네"), Segment(id: 2, speaker: .remote(1), start: 3, end: 40, text: "길게")]
        let enroller = VoiceEnroller(store: voice)
        await #expect(throws: VoiceEnroller.Problem.tooShort) { try await enroller.enroll(.person(1), of: transcript, in: place) }
        await #expect(throws: VoiceEnroller.Problem.tooShort) { try await enroller.enroll(.remote(1), of: transcript, in: place) }
        await #expect(throws: VoiceEnroller.Problem.tooShort) { try await enroller.enroll(reading: [Int16](repeating: 0, count: 16_000 * 20)) }
        #expect(!FileManager.default.fileExists(atPath: voice.folder.path))
    }
}
