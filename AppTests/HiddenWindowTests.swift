import Foundation
import NotetakerKit
import Testing
@testable import Notetaker

/// 큰 창이 가려진 동안에는 보이는 글을 멈추고, 다시 보이면 빠짐없이 맞춘다
@Suite @MainActor struct HiddenWindowTests {
    @Test func 가려진_동안_온_글은_다시_보일_때_한_번에_나온다() throws {
        let store = MeetingStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.root) }
        let meeting = Meeting(title: "회의", status: .recording, staysLocal: true)
        let recorder = Recorder(meeting: meeting, folder: try store.create(meeting), store: store)
        func say(_ text: String, at start: Double) { recorder.receive(.transcript(.final(Segment(id: 1, speaker: .me, start: start, end: start + 1, text: text)))) }

        say("하나", at: 0)
        recorder.isWindowVisible = false
        say("둘", at: 1)
        recorder.receive(.transcript(.draft(.other, "셋")))
        recorder.receive(.level(.mic, 0.5))
        #expect(recorder.segments.map(\.text) == ["하나"])
        #expect(recorder.drafts.isEmpty)
        // 작은 창이 보여 주는 소리 크기는 멈추지 않는다
        #expect(recorder.levels[.mic] == 0.5)

        recorder.isWindowVisible = true
        #expect(recorder.segments.map(\.text) == ["하나", "둘"])
        #expect(recorder.segments.map(\.id) == [1, 2])
        #expect(recorder.drafts == [.other: "셋"])
        say("넷", at: 3)
        #expect(recorder.segments.map(\.id) == [1, 2, 3])
    }
}
