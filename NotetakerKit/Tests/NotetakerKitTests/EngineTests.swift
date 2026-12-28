import Foundation
import Testing
@testable import NotetakerKit

/// 녹음을 밖으로 보내는 기능이라, 켜지 않은 회의가 나가지 않는 것과 실패해도 글이 남는 것을 지킨다.
struct EngineTests {
    let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    private actor Calls {
        private(set) var files: [String] = []
        func add(_ name: String) { files.append(name) }
    }

    private struct Stub: SpeechRecognizer {
        let engine: SpeechEngine
        let calls: Calls
        var failsOn: String?

        func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
            await calls.add(url.lastPathComponent)
            if failsOn == url.lastPathComponent { throw GeminiRecognizer.Failure.busy }
            // 두 트랙의 글이 같으면 새어 든 말로 걸러진다
            return ([TimedWord(" \(engine.rawValue): \(speaker == .me ? "시작하겠습니다" : "반갑습니다").", start: 0, end: 1, speaker: speaker)], 1)
        }
    }

    private func run(staysLocal: Bool?, failsOn: String? = nil, hasKey: Bool = true) async throws -> (Meeting, [Segment], cloud: [String]) {
        let store = MeetingStore(root: folder.url), cloud = Calls(), local = Calls()
        let meeting = Meeting(title: "회의", wantsSummary: false, staysLocal: staysLocal)
        let place = try store.create(meeting)
        for name in ["mic.m4a", "system.m4a"] { try Data().write(to: place.audio.appending(path: name)) }
        let engines = SpeechEngines(cloud: hasKey ? Stub(engine: .gemini, calls: cloud, failsOn: failsOn) : nil, local: [Stub(engine: .apple, calls: local)])
        let done = await MeetingProcessor(store: store, separator: nil, engines: engines).process(meeting, in: place, provider: nil)
        return (done, store.transcript(in: place), await cloud.files)
    }

    @Test func 켜_둔_회의만_보낸다() async throws {
        let (meeting, transcript, cloud) = try await run(staysLocal: false)
        #expect(cloud == ["mic.m4a", "system.m4a"])
        #expect(meeting.engine == .gemini && meeting.notice == nil && !meeting.missedCloud)
        #expect(transcript.allSatisfy { $0.text.hasPrefix("gemini") } && transcript.count == 2)
    }

    @Test(arguments: [true, nil]) func 이_맥에서만이거나_고른_적_없는_예전_회의는_보내지_않는다(staysLocal: Bool?) async throws {
        let (meeting, transcript, cloud) = try await run(staysLocal: staysLocal)
        #expect(cloud.isEmpty)
        #expect(meeting.engine == .apple && meeting.notice == nil && !meeting.missedCloud && transcript.count == 2)
    }

    @Test func 저장한_예전_회의에는_보내도_된다는_표시가_없다() throws {
        let old = #"{"id":"8F0C2B1E-4C62-4B0E-9B8C-1B1C9A2D3E4F","title":"옛 회의","titleIsCustom":false,"startedAt":0,"duration":1,"status":"waiting","wantsSummary":true}"#
        #expect(try JSONDecoder().decode(Meeting.self, from: Data(old.utf8)).staysLocal == nil)
    }

    @Test func 중간에_실패하면_모든_트랙을_기기에서_받아쓰고_알린다() async throws {
        let (meeting, transcript, _) = try await run(staysLocal: false, failsOn: "system.m4a")
        #expect(transcript.count == 2 && transcript.allSatisfy { $0.text.hasPrefix("apple") })
        #expect(meeting.engine == .apple && meeting.missedCloud && meeting.problem == nil)
        #expect(meeting.notice?.contains("이 기기에서 받아썼습니다") == true)
    }

    @Test func 키가_없으면_기기에서_받아쓴다() async throws {
        let (meeting, transcript, _) = try await run(staysLocal: false, hasKey: false)
        #expect(transcript.count == 2 && meeting.missedCloud && meeting.notice?.contains("키가 없어") == true)
    }

    @Test func 요청마다_보관을_끄고_용어를_넘긴다() throws {
        let body = GeminiRecognizer.body(["type": "audio"], Glossary(text: "Redis = 레디스\n정하린"))
        #expect(body["store"] as? Bool == false)
        let config = try #require((body["generation_config"] as? [String: Any])?["transcription_config"] as? [String: Any])
        #expect(config["custom_vocabulary"] as? [String] == ["Redis", "정하린"] && config["language_codes"] as? [String] == ["ko-KR"])
        let empty = GeminiRecognizer.body([:], Glossary())["generation_config"] as? [String: Any]
        #expect((empty?["transcription_config"] as? [String: Any])?["custom_vocabulary"] == nil)
    }

    @Test func 바이트_자리로_온_낱말을_글로_되돌린다() throws {
        // "네, 좋아요. API로" 첫 낱말의 0은 빠져서 온다
        let text = "네, 좋아요. API로"
        let marks: [[String: Any]] = [
            ["type": "word_info", "end_index": 3, "end_offset": "0.400s"],
            ["type": "word_info", "start_index": 5, "end_index": 14, "start_offset": "0.500s", "end_offset": "1.100s"],
            ["type": "word_info", "start_index": 16, "end_index": 22, "start_offset": "1.500s", "end_offset": "2s"],
        ]
        let answer: [String: Any] = ["status": "completed", "steps": [["type": "model_output", "content": [["type": "text", "text": text, "annotations": marks]]]]]
        let words = try GeminiRecognizer.parse(JSONSerialization.data(withJSONObject: answer), speaker: .other)
        #expect(words.map(\.text) == [" 네,", " 좋아요.", " API로"])
        #expect(words.map(\.start) == [0, 0.5, 1.5] && words.map(\.end) == [0.4, 1.1, 2])
        #expect(words.map(\.text).joined() == " " + text)
    }

    @Test func 끝까지_오지_않은_답은_쓰지_않는다() {
        for body in [#"{"status":"incomplete","steps":[]}"#, "[]", ""] {
            #expect(throws: GeminiRecognizer.Failure.incomplete) { try GeminiRecognizer.parse(Data(body.utf8), speaker: .me) }
        }
        #expect(GeminiRecognizer.failure(code: 402, body: Data()) == .noCredit)
        #expect(GeminiRecognizer.failure(code: 429, body: Data()) == .busy)
        #expect(GeminiRecognizer.failure(code: 400, body: Data(#"{"error":{"message":"x","details":[{"reason":"API_KEY_INVALID"}]}}"#.utf8)) == .badKey)
    }
}
