import Foundation
import Testing
@testable import NotetakerKit

/// "이 맥에서만"인 회의의 녹음과 글이 나가지 않는지, 보내기로 한 회의는 나가는지를 가짜 서버와 가짜 도구가 받은 수로 본다.
@Suite(.serialized) final class OutboundTests {
    private static let tools = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../tools").standardizedFileURL
    private let folder: TemporaryFolder
    private let store: MeetingStore
    private let server = Process()
    private let endpoint: URL
    private let log: URL
    private let toolLog: URL
    /// 상황을 환경 변수로 받는 가짜 도구를 감싼 것. 환경 변수를 바꾸면 함께 도는 다른 시험과 섞인다
    private let tool: URL

    init() async throws {
        folder = try TemporaryFolder()
        store = MeetingStore(root: folder.url.appending(path: "회의", directoryHint: .isDirectory))
        log = folder.url.appending(path: "server.log")
        toolLog = folder.url.appending(path: "tool.log")
        let port = Int.random(in: 20_000..<60_000)
        endpoint = URL(string: "http://127.0.0.1:\(port)/v1beta/")!
        FileManager.default.createFile(atPath: log.path, contents: nil)
        tool = folder.url.appending(path: "claude")
        try "#!/bin/sh\nNOTETAKER_CLAUDE_MODE='ok|\(toolLog.path)' exec '\(Self.tools.path)/fake_claude.py' \"$@\"\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        server.executableURL = URL(filePath: "/usr/bin/python3")
        // 답을 늦춰, 가고 있는 동안 표시를 켤 틈을 만든다
        server.arguments = [Self.tools.appending(path: "fake_gemini.py").path, "\(port)", Self.mode, "0.4"]
        server.standardError = try FileHandle(forWritingTo: log)
        try server.run()
        for _ in 0..<100 {
            if (try? await URLSession.shared.data(from: endpoint)) != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    deinit { server.terminate() }

    /// 429를 두 번 준 뒤에 답한다. 다시 보내는 길까지 지난다
    private static let mode = "busy"

    private struct Ear: SpeechRecognizer {
        let engine = SpeechEngine.apple
        func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
            ([TimedWord("기기에서 받아쓴 글입니다.", start: 0, end: 2, speaker: speaker)], 2)
        }
    }

    enum Way: CaseIterable { case gemini, claude }

    private func provider(_ way: Way) -> any SummaryProvider {
        way == .gemini ? GeminiProvider(key: "k", endpoint: endpoint, retryDelays: [0.3, 0.3, 0.3]) : ClaudeProvider(tool: tool)
    }

    private var processor: MeetingProcessor {
        MeetingProcessor(store: store, separator: nil, engines: SpeechEngines(cloud: GeminiRecognizer(key: "k", endpoint: endpoint, retryDelays: [0.3, 0.3, 0.3]), local: [Ear()]))
    }

    private func meeting(staysLocal: Bool?, transcript: Bool) throws -> (Meeting, MeetingStore.Folder) {
        let meeting = Meeting(title: "회의", status: .ready, people: 1, staysLocal: staysLocal), place = try store.create(meeting)
        try FileManager.default.createDirectory(at: folder.url.appending(path: "chunks"), withIntermediateDirectories: true)
        let writer = ChunkWriter(directory: folder.url.appending(path: "chunks"), track: .mic)
        for second in 0..<8 { try writer.append((0..<16_000).map { second % 4 == 0 ? Int16(8000 * sin(Double($0) * 0.1)) : 0 }, at: Double(second)) }
        writer.close()
        let sound = try #require(AudioChunk.list(in: folder.url.appending(path: "chunks")).first?.url)
        try FileManager.default.copyItem(at: sound, to: place.audio.appending(path: "mic.caf"))
        if transcript { try store.save([Segment(id: 1, speaker: .me, start: 0, end: 1, text: "예약 조회 쿼리를 이번 주 금요일까지 고치겠습니다.")], in: place) }
        return (meeting, place)
    }

    /// 서버가 받은 녹음과 글, 도구가 받은 글
    private var sent: (audio: Int, text: Int, tool: Int) {
        let lines = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n")
        let calls = ((try? String(contentsOf: toolLog, encoding: .utf8)) ?? "").split(separator: "\n").count
        return (lines.count { $0.hasPrefix("받아쓰기") || $0.hasPrefix("올림") }, lines.count { $0 == "정리" }, calls)
    }

    private func until(_ isTrue: () -> Bool) async throws {
        for _ in 0..<400 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(isTrue())
    }

    @Test(arguments: Way.allCases, [true, nil]) func 표시가_있으면_녹음도_글도_나가지_않는다(way: Way, staysLocal: Bool?) async throws {
        let (first, place) = try meeting(staysLocal: staysLocal, transcript: false)
        let done = await processor.process(first, in: place, provider: provider(way))
        #expect(sent == (0, 0, 0))
        #expect(done.problem == LocalOnly().localizedDescription && done.engine == .apple && done.notice == nil)
        // 다시 정리해도 같고, 전에 한 정리는 남는다
        let old = MeetingSummary(title: "전", overview: [.init(text: "전에 한 것", sources: [1])], decisions: [], actions: [], topics: [], model: "m", createdAt: Date(timeIntervalSince1970: 0))
        try store.save(old, in: place)
        let again = await processor.resummarize(done, in: place, provider: provider(way))
        #expect(sent == (0, 0, 0) && again.problem == LocalOnly().localizedDescription)
        #expect(store.summary(in: place) == old && !store.transcript(in: place).isEmpty)
    }

    @Test(arguments: Way.allCases) func 표시가_없으면_녹음과_글이_나간다(way: Way) async throws {
        let (first, place) = try meeting(staysLocal: false, transcript: false)
        let done = await processor.process(first, in: place, provider: provider(way))
        #expect(done.problem == nil && done.engine == .gemini && store.summary(in: place) != nil)
        // 녹음은 429 두 번 뒤에 세 번째로 받는다
        #expect(sent == (3, way == .gemini ? 1 : 0, way == .claude ? 1 : 0))
    }

    @Test func 받아쓰는_중에_켜면_다시_보내지_않고_글도_나가지_않는다() async throws {
        let (first, place) = try meeting(staysLocal: false, transcript: false)
        let processor = processor, provider = provider(.claude)
        let work = Task { await processor.process(first, in: place, provider: provider) }
        try await until { sent.audio == 1 }
        Outbound.mark(first.id, staysLocal: true) {}
        let done = await work.value
        #expect(sent == (1, 0, 0))
        #expect(done.engine == .apple && done.problem == LocalOnly().localizedDescription)
        // 처리하는 쪽이 들고 있던 옛 값으로 파일의 표시를 지우지 않는다
        #expect(done.staysLocal == true && store.meeting(in: place)?.staysLocal == true)
        // 풀면 다시 나간다
        Outbound.mark(first.id, staysLocal: false) {}
        var free = done
        free.staysLocal = false
        #expect(await processor.resummarize(free, in: place, provider: provider).problem == nil)
        #expect(sent == (1, 0, 1))
    }

    @Test func 정리를_다시_보내려_기다리는_중에_켜면_보내지_않는다() async throws {
        let (first, place) = try meeting(staysLocal: false, transcript: true)
        let processor = processor, provider = provider(.gemini)
        let work = Task { await processor.resummarize(first, in: place, provider: provider) }
        try await until { sent.text == 1 }
        Outbound.mark(first.id, staysLocal: true) {}
        #expect(await work.value.problem == LocalOnly().localizedDescription)
        #expect(sent == (0, 1, 0))
    }

    @Test func 어느_회의인지_모르는_전송은_막는다() async throws {
        let request = SummaryRequest(transcript: [Segment(id: 1, speaker: .me, start: 0, end: 1, text: "글")], memo: "", glossary: Glossary(), date: .now)
        for way in Way.allCases { await #expect(throws: LocalOnly()) { try await provider(way).summarize(request) } }
        #expect(sent == (0, 0, 0))
    }
}
