import Foundation
import Testing
@testable import NotetakerKit

/// 회의 중에 울린 알림음처럼, 소리는 났지만 말이 없는 트랙이 다른 트랙의 글까지 버리게 하지 않는다.
struct SilentTrackTests {
    let place: TemporaryFolder
    let store: MeetingStore

    init() throws {
        place = try TemporaryFolder()
        store = MeetingStore(root: place.url)
    }

    /// 파일 이름마다 정해 둔 글을 준다. 글이 없으면 소리만 난 것으로 답한다.
    private struct Cloud: SpeechRecognizer {
        let engine = SpeechEngine.gemini
        let words: [String: String]
        func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
            guard let text = words[url.deletingPathExtension().lastPathComponent] else { throw GeminiRecognizer.Failure.noWords(seconds: 7.2) }
            return ([TimedWord(" " + text, start: 1, end: 3, speaker: speaker)], 20)
        }
    }

    private struct Local: SpeechRecognizer {
        let engine = SpeechEngine.nano
        func transcribe(_ url: URL, speaker: Speaker, glossary: Glossary, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [TimedWord], duration: Double) {
            ([TimedWord(" 기기에서 쓴 글", start: 1, end: 3, speaker: speaker)], 20)
        }
    }

    private func process(_ words: [String: String]) async throws -> (Meeting, [String]) {
        let meeting = Meeting(title: "회의", wantsSummary: false, staysLocal: false)
        let folder = try store.create(meeting)
        for name in ["mic", "system"] { try Data().write(to: folder.audio.appending(path: "\(name).m4a")) }
        let done = await MeetingProcessor(store: store, separator: nil, engines: SpeechEngines(cloud: Cloud(words: words), local: [Local()])).process(meeting, in: folder, provider: nil)
        return (done, store.transcript(in: folder).map(\.text))
    }

    @Test func 맥_소리에_알림음만_있으면_마이크의_글을_그대로_쓴다() async throws {
        let (meeting, texts) = try await process(["mic": "회의를 시작하겠습니다."])
        #expect(meeting.status == .ready && meeting.engine == .gemini)
        #expect(texts == ["회의를 시작하겠습니다."])
        #expect(meeting.notice == "맥에서 난 소리 7초에서는 말을 찾지 못했습니다.")
    }

    @Test func 듣기만_한_회의는_상대의_글을_쓴다() async throws {
        let (meeting, texts) = try await process(["system": "들리시나요?"])
        #expect(meeting.engine == .gemini && texts == ["들리시나요?"])
        #expect(meeting.notice == "마이크 소리 7초에서는 말을 찾지 못했습니다.")
    }

    @Test func 어디에도_글이_없으면_기기에서_받아쓴다() async throws {
        let (meeting, texts) = try await process([:])
        #expect(meeting.engine == .nano && texts.contains("기기에서 쓴 글"))
        #expect(meeting.notice?.contains("말을 찾지 못했습니다") == true)
    }
}
