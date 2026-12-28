import Foundation
import NotetakerKit
import Testing

/// 처음 쓰는 사람과 허락. 허락하지 않은 곳으로는 키가 있거나 로그인되어 있어도 나가지 않아야 한다.
extension SummaryMethodTests {
    /// 새로 쓰는 사람으로 시작한다. 끝나면 전부터 쓰던 사람으로 되돌린다.
    private func asNew(_ work: () async throws -> Void) async throws {
        Setting.store.removeObject(forKey: Setting.summaryMethod)
        setenv("NOTETAKER_NEW", "reset", 1)
        Consent.settle(hasMeetings: false)
        setenv("NOTETAKER_NEW", "keep", 1)
        defer {
            unsetenv("NOTETAKER_NEW")
            Consent.settle(hasMeetings: true)
        }
        try await work()
    }

    /// 허락한 곳의 수
    private var given: Int { Consent.allCases.filter(\.isGiven).count }

    private var fakeClaude: String { URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../tools/fake_claude.py").standardizedFileURL.path }

    @Test func 새로_쓰는_사람은_모두_꺼진_채_시작하고_쓰던_사람은_그대로다() async throws {
        Consent.settle(hasMeetings: true)
        #expect(given == Consent.allCases.count && !Setting.store.bool(forKey: Setting.isNew))
        try await asNew {
            #expect(given == 0 && Setting.store.bool(forKey: Setting.isNew))
            // 다시 켜도 고른 것이 남는다
            Consent.google.set(true)
            Consent.settle(hasMeetings: true)
            #expect(Consent.google.isGiven && !Consent.anthropic.isGiven)
        }
        #expect(given == Consent.allCases.count)
    }

    @Test func 허락하기_전에는_키와_로그인이_있어도_보내지_않는다() async throws {
        try await asNew {
            setenv("NOTETAKER_CLAUDE", fakeClaude, 1)
            let (model, id) = try meeting(staysLocal: false)
            await model.checkClaude()
            #expect(model.hasKey && model.claudeStatus == .ready && model.isNew)
            #expect(model.route == SendingText.Route())
            model.resummarize(id)
            #expect(model.alert?.contains("허용하지 않아") == true && model.item(id)?.meeting.status == .ready && model.item(id)?.summary == nil)

            model.set(.anthropic, true)
            #expect(model.route == SendingText.Route(summary: .claude))
            try await resummarize(model, id)
            #expect(model.item(id)?.summary?.model == ClaudeProvider.defaultModel)
        }
    }

    @Test func Google만_허락하면_Gemini로_정리하고_Claude로는_보내지_않는다() async throws {
        try await asNew {
            setenv("NOTETAKER_CLAUDE", fakeClaude, 1)
            let (model, _) = try meeting(staysLocal: false)
            await model.checkClaude()
            model.set(.google, true)
            #expect(model.route == SendingText.Route(audio: true, summary: .gemini))
            model.set(.google, false)
            #expect(model.route == SendingText.Route())
        }
    }

    @Test func 처리하는_중에_거두면_다음_전송이_막힌다() async throws {
        let provider = AllowedProvider(inner: SlowSummary(), consent: .anthropic), recognizer = AllowedRecognizer(inner: FakeRecognizer(engine: .gemini, ear: SlowEar()), consent: .google)
        try await asNew {
            await #expect(throws: NotAllowed.self) { try await provider.summarize(SummaryRequest(transcript: [], memo: "", glossary: Glossary(), date: .now)) }
            await #expect(throws: NotAllowed.self) { try await recognizer.transcribe(URL(filePath: "/dev/null"), speaker: .me, glossary: Glossary()) { _ in } }
        }
    }
}

struct RoomLeftTests {
    @Test func 구십_분이_안_되는_공간만_알린다() {
        #expect(RoomLeft.warning(free: 45_000 * 60 * 90, tracks: 1) == nil)
        #expect(RoomLeft.warning(free: 45_000 * 60 * 90, tracks: 2)?.contains("45분쯤") == true)
        #expect(RoomLeft.warning(free: 0, tracks: 1)?.contains("0분쯤") == true)
        #expect(RoomLeft.warning(at: URL(filePath: "/tmp"), tracks: 2) == nil)
    }
}
