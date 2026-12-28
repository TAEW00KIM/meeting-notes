import Foundation
import Testing
@testable import NotetakerKit

/// 앱이 뒤로 가도 끝나는 길로 보낼 때: 나누는 자리, 시각 되돌리기, 두 번 보내지 않게 하는 이름
struct CourierTests {
    /// 요청 이름을 적어 두고 정해진 답을 준다.
    private actor FakeCourier: Courier {
        private(set) var names: [String] = []
        private(set) var bodies: [Data] = []
        private var codes: [Int]
        let answer: Data

        init(codes: [Int] = [], answer: Data) { self.codes = codes; self.answer = answer }

        func send(_ request: URLRequest, name: String, body: @Sendable () async throws -> URL) async throws -> (Data, Int) {
            names.append(name)
            let file = try await body()
            bodies.append(try Data(contentsOf: file))
            try FileManager.default.removeItem(at: file)
            return (answer, codes.isEmpty ? 200 : codes.removeFirst())
        }
    }

    private static let free = Meeting(title: "", staysLocal: false)

    @Test(arguments: [true, nil]) func 이_기기에서만인_회의는_맡기지_않고_바쁠_때_켜도_다시_맡기지_않는다(staysLocal: Bool?) async throws {
        let request = SummaryRequest(transcript: [Segment(id: 1, speaker: .me, start: 0, end: 1, text: "안녕하세요")], memo: "", glossary: Glossary(), date: .now)
        let none = FakeCourier(answer: Self.answer)
        await #expect(throws: LocalOnly()) {
            try await Outbound.sending(Meeting(title: "", staysLocal: staysLocal)) { try await GeminiProvider(key: "k", dispatch: Dispatch(none, prefix: "a")).summarize(request) }
        }
        #expect(await none.names.isEmpty)
        let busy = FakeCourier(codes: [429, 200], answer: Self.answer), meeting = Meeting(title: "", staysLocal: false)
        let work = Task { try await Outbound.sending(meeting) { try await GeminiProvider(key: "k", retryDelays: [0.5], dispatch: Dispatch(busy, prefix: "a")).summarize(request) } }
        while await busy.names.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        Outbound.mark(meeting.id, staysLocal: true) {}
        await #expect(throws: LocalOnly()) { try await work.value }
        #expect(await busy.names.count == 1)
    }

    private static let answer = Data(#"{"status":"completed","steps":[{"content":[{"text":"안녕하세요","annotations":[{"type":"word_info","start_offset":"0.2s","end_offset":"0.8s"}]}]}]}"#.utf8)

    private func levels(_ parts: [(seconds: Double, level: Double)]) -> [Double] {
        parts.flatMap { Array(repeating: $0.level, count: Int(($0.seconds / SpeechRegions.step).rounded())) }
    }

    /// 1초 말하고 3초 쉬기를 되풀이하는 소리
    private func recording(in folder: TemporaryFolder, seconds: Int) throws -> URL {
        let writer = ChunkWriter(directory: folder.url, track: .mic)
        for second in 0..<seconds { try writer.append((0..<16_000).map { second % 4 == 0 ? Int16(8000 * sin(Double($0) * 0.1)) : 0 }, at: Double(second)) }
        writer.close()
        return try #require(AudioChunk.list(in: folder.url).first?.url)
    }

    @Test func 한도를_넘으면_쉬는_곳에서_나누고_시각이_이어진다() {
        let levels = levels((0..<10).flatMap { _ in [(8.0, -20.0), (3.0, -70.0)] })
        let whole = VoicedAudio(levels: levels), parts = whole.parts(every: 30, levels)
        #expect(parts.count == 4)
        #expect(parts.flatMap(\.pieces).map(\.original) == whole.pieces.map(\.original))
        #expect(parts.allSatisfy { $0.pieces[0].start == 0 && $0.voiced <= 30 })
        #expect(abs(parts[1].restore(TimedWord("말", start: 1, end: 2, speaker: .me)).start - (parts[1].pieces[0].original.lowerBound + 1)) < 0.001)
    }

    @Test func 쉬지_않는_긴_소리는_가장_조용한_데서_자른다() {
        let levels = levels([(5, -70), (55, -20), (0.1, -30), (60, -20), (5, -70)])
        let parts = VoicedAudio(levels: levels).parts(every: 60, levels)
        #expect(parts.count >= 2 && parts.allSatisfy { $0.voiced <= 60.001 })
        #expect(abs(parts[0].pieces[0].original.upperBound - 60) < 0.2)
        #expect(parts[0].pieces.last?.original.upperBound == parts[1].pieces.first?.original.lowerBound)
    }

    @Test func 같은_녹음은_같은_이름으로_용어가_다르면_다른_이름으로_맡긴다() async throws {
        // 더 길면 가짜 답에 없는 말소리를 다시 묻는다
        let folder = try TemporaryFolder(), url = try recording(in: folder, seconds: 8)
        let courier = FakeCourier(answer: Self.answer)
        for glossary in [Glossary(), Glossary(), Glossary(text: "Redis = 레디스")] {
            let engine = GeminiRecognizer(key: "비밀키", retryDelays: [], dispatch: Dispatch(courier, prefix: "회의1"))
            let words = try await Outbound.sending(Self.free) { try await engine.transcribe(url, speaker: .me, glossary: glossary) { _ in }.words }
            #expect(words.map(\.text) == [" 안녕하세요"])
        }
        let names = await courier.names
        #expect(names.count == 3 && names[0] == names[1] && names[1] != names[2])
        #expect(names.allSatisfy { $0.hasPrefix("회의1-") && !$0.contains("비밀키") })
        let bodies = await courier.bodies
        #expect(bodies.allSatisfy { !String(decoding: $0, as: UTF8.self).contains("비밀키") && String(decoding: $0, as: UTF8.self).contains(#""store":false"#) })
    }

    @Test func 건너뛴_말소리를_그_자리만_다시_묻고_안_되면_받은_글로_마친다() async throws {
        // 0, 4, 8, 12, 16초에 1초씩 말하는데 답에는 첫마디만 있다
        let folder = try TemporaryFolder(), url = try recording(in: folder, seconds: 20)
        func run(_ courier: FakeCourier) async throws -> [TimedWord] {
            try await Outbound.sending(Self.free) { try await GeminiRecognizer(key: "k", retryDelays: [], dispatch: Dispatch(courier, prefix: "a")).transcribe(url, speaker: .me, glossary: Glossary()) { _ in }.words }
        }
        let courier = FakeCourier(answer: Self.answer), words = try await run(courier), names = await courier.names, bodies = await courier.bodies
        #expect(words.count >= 2 && words[0].start < 1 && words[1].start > 3)
        // 물을 때마다 이름이 달라야 받아 둔 답을 잘못 쓰지 않는다. 묻는 양은 줄어든다
        #expect(names.count == 1 + GeminiRecognizer.extraRounds && Set(names).count == names.count && bodies[1].count < bodies[0].count)
        let failing = FakeCourier(codes: [200, 500], answer: Self.answer)
        #expect(try await run(failing).count == 1)
        #expect(await failing.names.count == 2)
    }

    @Test func 바쁘면_다시_보내고_키가_틀리면_바로_그만둔다() async throws {
        let folder = try TemporaryFolder(), url = try recording(in: folder, seconds: 8)
        let busy = FakeCourier(codes: [429, 503], answer: Self.answer)
        _ = try await Outbound.sending(Self.free) { try await GeminiRecognizer(key: "k", retryDelays: [0, 0], dispatch: Dispatch(busy, prefix: "a")).transcribe(url, speaker: .me, glossary: Glossary()) { _ in } }
        #expect(await busy.names.count == 3)
        let denied = FakeCourier(codes: [401, 200], answer: Self.answer)
        await #expect(throws: GeminiRecognizer.Failure.badKey) {
            try await Outbound.sending(Self.free) { try await GeminiRecognizer(key: "k", retryDelays: [0, 0], dispatch: Dispatch(denied, prefix: "a")).transcribe(url, speaker: .me, glossary: Glossary()) { _ in } }
        }
        #expect(await denied.names.count == 1)
    }

    @Test func 없는_모델이면_모델_이름을_알리고_다시_보내지_않는다() async throws {
        let courier = FakeCourier(codes: [404, 200], answer: Self.answer)
        let request = SummaryRequest(transcript: [Segment(id: 1, speaker: .me, start: 0, end: 1, text: "안녕하세요")], memo: "", glossary: Glossary(), date: .now)
        await #expect(throws: SummaryError.noModel("gemini-없음")) {
            try await Outbound.sending(Self.free) { try await GeminiProvider(key: "k", model: "gemini-없음", retryDelays: [0], dispatch: Dispatch(courier, prefix: "a")).summarize(request) }
        }
        #expect(await courier.names.count == 1)
    }

    @Test func 나눠_온_정리를_이어_붙이고_끝까지_오지_않은_것은_쓰지_않는다() throws {
        func event(_ text: String, _ end: String? = nil) throws -> String {
            var candidate: [String: Any] = ["content": ["parts": [["text": text]]]]
            candidate["finishReason"] = end
            return "data: " + String(decoding: try JSONSerialization.data(withJSONObject: ["candidates": [candidate]]), as: UTF8.self) + "\r\n\r\n"
        }
        let start = try event(#"{"title":"회의","overview":[{"text":"요"#), end = try event(#"약","sources":[1]}],"decisions":[],"actions":[],"topics":[]}"#)
        let summary = try GeminiProvider.parse(Data((start + end + event("", "STOP")).utf8))
        #expect(summary.title == "회의" && summary.overview.map(\.text) == ["요약"])
        #expect(throws: SummaryError.unreadable) { try GeminiProvider.parse(Data((start + end).utf8)) }
        #expect(throws: SummaryError.truncated) { try GeminiProvider.parse(Data((start + event("", "MAX_TOKENS")).utf8)) }
    }

    private struct Skipping: SpeakerSeparator {
        func turns(in url: URL, people: Int?, words: [TimedWord]) async throws -> [SpeakerTurn] { throw SeparationSkipped("메모리가 모자랍니다") }
    }

    private struct Broken: SpeechRecognizer {
        let engine: SpeechEngine
        let error: any Error
        func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) { throw error }
    }

    @Test func 둘_다_실패하면_두_까닭을_함께_알린다() async throws {
        let folder = try TemporaryFolder(), store = MeetingStore(root: folder.url)
        let meeting = Meeting(title: "회의", wantsSummary: false, staysLocal: false), place = try store.create(meeting)
        try Data().write(to: place.audio.appending(path: "mic.m4a"))
        let engines = SpeechEngines(cloud: Broken(engine: .gemini, error: GeminiRecognizer.Failure.noCredit), local: [Broken(engine: .apple, error: TranscriptionError.unsupported)])
        let problem = await MeetingProcessor(store: store, separator: nil, engines: engines).process(meeting, in: place, provider: nil).problem ?? ""
        #expect(problem.contains("잔액이 부족합니다") && problem.contains("받아쓰기를 쓸 수 없습니다"))
    }

    private struct Fixed: SpeechRecognizer {
        let engine = SpeechEngine.apple
        func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
            ([TimedWord(" 시작합니다.", start: 0, end: 1, speaker: speaker)], 1)
        }
    }

    @Test func 사람을_나누지_않아도_글은_남고_까닭을_알린다() async throws {
        let folder = try TemporaryFolder(), store = MeetingStore(root: folder.url)
        let meeting = Meeting(title: "회의", wantsSummary: false, staysLocal: true), place = try store.create(meeting)
        try Data().write(to: place.audio.appending(path: "mic.m4a"))
        let done = await MeetingProcessor(store: store, separator: Skipping(), engines: SpeechEngines(local: [Fixed()])).process(meeting, in: place, provider: nil)
        #expect(done.notice == "메모리가 모자랍니다" && done.problem == nil && store.transcript(in: place).count == 1)
    }
}
