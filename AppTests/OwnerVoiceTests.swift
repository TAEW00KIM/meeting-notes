import Foundation
import NotetakerKit
import Testing

/// 목소리를 기억할지 묻는 때. 특징을 뽑는 모델은 부르지 않는다.
@Suite(.serialized) @MainActor
final class OwnerVoiceTests {
    private let root = URL(filePath: "/tmp/nt-apptests", directoryHint: .isDirectory).appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private let model: AppModel
    private let id: UUID

    init() throws {
        // 시험 폴더가 정해지지 않았으면 실제로 등록한 목소리를 지우게 된다
        try #require(Setting.testHome != nil)
        try MyVoiceStore.standard.remove()
        let store = MeetingStore(root: root), meeting = Meeting(title: "회의", status: .ready, staysLocal: true)
        id = meeting.id
        try store.save([
            Segment(id: 1, speaker: .person(1), start: 0, end: 20, text: "길게 한 말"), Segment(id: 2, speaker: .person(2), start: 20, end: 22, text: "짧은 말"),
            Segment(id: 3, speaker: .remote(1), start: 22, end: 50, text: "화상 상대의 긴 말"),
        ], in: store.create(meeting))
        model = AppModel(store: store, separator: nil)
    }

    isolated deinit {
        guard Setting.testHome != nil else { return }
        try? MyVoiceStore.standard.remove()
        try? FileManager.default.removeItem(at: root)
    }

    private func asks(_ speaker: Speaker, _ name: String = "나") async throws -> Bool {
        model.owner.question = nil
        model.renameSpeaker(speaker, in: id, to: name)
        try await Task.sleep(for: .milliseconds(800))
        return model.owner.question?.speaker == speaker
    }

    @Test func 꺼_두었으면_나로_골라도_묻지_않고_저장하지_않는다() async throws {
        #expect(!model.owner.voice.isOn)
        #expect(try await !asks(.person(1)))
        #expect(!MyVoiceStore.standard.load().isReady)
    }

    @Test func 켜_두면_나로_골랐을_때만_묻고_대답하기_전에는_저장하지_않는다() async throws {
        model.owner.setOn(true)
        #expect(MyVoiceStore.standard.load().isOn)
        #expect(try await !asks(.person(1), "정하린"))
        #expect(try await asks(.person(1)))
        // 너무 짧게 말한 사람과 화상으로 들린 사람은 묻지 않는다
        #expect(try await !asks(.person(2)))
        #expect(try await !asks(.remote(1)))
        #expect(!MyVoiceStore.standard.load().isReady)
    }

    @Test func 예시_회의의_만든_목소리는_기억할지_묻지_않는다() async throws {
        let store = MeetingStore(root: root), folder = try #require(store.loadAll().first?.1)
        try store.save(MeetingSummary(title: "예시", overview: [], decisions: [], actions: [], topics: [], model: SampleMeeting.maker), in: folder)
        model.reload()
        model.owner.setOn(true)
        #expect(try await !asks(.person(1)))
    }

    @Test func 지우면_꺼지고_다시_묻지_않는다() async throws {
        model.owner.setOn(true)
        model.owner.remove()
        #expect(!model.owner.voice.isOn && !MyVoiceStore.standard.load().isOn)
        #expect(try await !asks(.person(1)))
    }

    /// 마이크를 켜지 않고 화면의 상태만 본다
    @Test func 등록하지_않은_채로_창을_닫아도_아무것도_남지_않는다() async throws {
        await model.owner.cancelReading()
        #expect(model.owner.step == .ready && !model.owner.voice.isReady)
    }
}
