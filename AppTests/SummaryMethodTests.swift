import Foundation
import NotetakerKit
import Testing

/// 정리 방법을 구독으로 골랐을 때. 진짜 도구와 서버는 부르지 않는다.
@Suite(.serialized) @MainActor
final class SummaryMethodTests {
    private let root = URL(filePath: "/tmp/nt-apptests", directoryHint: .isDirectory).appending(path: UUID().uuidString, directoryHint: .isDirectory)

    init() {
        Setting.store.set(SummaryMethod.claude.rawValue, forKey: Setting.summaryMethod)
        // API로 넘어가면 이 주소로 연결하다 실패해 "Gemini"라는 까닭이 남는다
        setenv("NOTETAKER_ENDPOINT", "http://127.0.0.1:9/v1beta/", 1)
    }

    isolated deinit {
        Setting.store.removeObject(forKey: Setting.summaryMethod)
        unsetenv("NOTETAKER_ENDPOINT")
        unsetenv("NOTETAKER_CLAUDE")
        try? FileManager.default.removeItem(at: root)
    }

    func meeting(staysLocal: Bool) throws -> (AppModel, UUID) {
        let store = MeetingStore(root: root), meeting = Meeting(title: "회의", status: .ready, staysLocal: staysLocal)
        try store.save([Segment(id: 1, speaker: .me, start: 0, end: 1, text: "처음 글")], in: store.create(meeting))
        return (AppModel(store: store, separator: nil), meeting.id)
    }

    func resummarize(_ model: AppModel, _ id: UUID) async throws {
        model.resummarize(id)
        for _ in 0..<1000 where model.item(id)?.meeting.status != .ready { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func 고른_적이_없고_Claude를_쓸_수_없으면_Gemini로_보낸다() async throws {
        Setting.store.removeObject(forKey: Setting.summaryMethod)
        let (model, id) = try meeting(staysLocal: false)
        try await resummarize(model, id)
        #expect(model.claudeStatus == .missing && model.method == .gemini)
        #expect(model.item(id)?.meeting.problem?.hasPrefix("Gemini에 연결하지 못했습니다") == true)
        #expect(Setting.store.string(forKey: Setting.summaryMethod) == nil)
    }

    @Test func 고른_적이_없고_구독으로_로그인되어_있으면_Claude로_보낸다() async throws {
        Setting.store.removeObject(forKey: Setting.summaryMethod)
        setenv("NOTETAKER_CLAUDE", URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../tools/fake_claude.py").standardizedFileURL.path, 1)
        let (model, id) = try meeting(staysLocal: false)
        try await resummarize(model, id)
        #expect(model.method == .claude && model.item(id)?.meeting.problem == nil)
        #expect(model.item(id)?.summary?.model == ClaudeProvider.defaultModel)
        // 직접 고르면 그 값을 따른다
        model.choose(.gemini)
        #expect(AppModel(store: MeetingStore(root: root), separator: nil).method == .gemini)
    }

    @Test func 구독을_직접_골랐으면_도구가_없어도_API로_보내지_않는다() async throws {
        let (model, id) = try meeting(staysLocal: false)
        #expect(model.hasKey)
        try await resummarize(model, id)
        #expect(model.item(id)?.meeting.problem == SubscriptionError.missing.localizedDescription)
        #expect(model.item(id)?.transcript.first?.text == "처음 글")
    }

    @Test func 이_맥에서만으로_둔_회의는_시작하지_않고_알린다() throws {
        let (model, id) = try meeting(staysLocal: true)
        model.resummarize(id)
        #expect(model.alert == LocalOnly().localizedDescription)
        #expect(model.item(id)?.meeting.status == .ready)
    }

    @Test func 전송_안내가_실제로_나가는_것과_맞는다() {
        for audio in [true, false] {
            for summary in [SummaryMethod.gemini, .claude, nil] {
                for staysLocal in [true, false] {
                    for summarizes in [true, false] {
                        let route = SendingText.Route(audio: audio, summary: summary)
                        let toGoogle = !staysLocal && (audio || (summarizes && summary == .gemini))
                        let toAnthropic = !staysLocal && summarizes && summary == .claude
                        for text in [
                            SendingText.afterRecording(staysLocal: staysLocal, summarizes: summarizes, route: route),
                            SendingText.afterRedo(staysLocal: staysLocal, summarizes: summarizes, route: route),
                        ] {
                            #expect(text.contains("Google") == toGoogle, "\(text)")
                            #expect(text.contains("Anthropic") == toAnthropic, "\(text)")
                        }
                        let drop = SendingText.drop(staysLocal: staysLocal, summarizes: summarizes, route: route)
                        #expect(drop.contains("Google") == (!staysLocal && audio) && drop.contains("Claude") == toAnthropic, "\(drop)")
                    }
                }
            }
        }
        #expect(SendingText.afterRecording(staysLocal: false, summarizes: true, route: .init(icloud: true)).contains("iCloud"))
        #expect(!SendingText.afterRecording(staysLocal: true, summarizes: true, route: .init(icloud: true)).contains("iCloud"))
    }
}
