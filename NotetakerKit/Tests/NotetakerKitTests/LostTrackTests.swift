import Foundation
import Testing
@testable import NotetakerKit

/// 저장하지 못해 멈춘 트랙이 녹음 중인 것처럼 남지 않는지 본다.
struct LostTrackTests {
    private actor Endless: AudioSource {
        nonisolated let track = Track.mic
        private(set) var isOn = false
        private var task: Task<Void, Never>?

        func start(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) async throws {
            isOn = true
            task = Task {
                while !Task.isCancelled {
                    sink(VoiceBuffer(samples: Array(repeating: 5000, count: 800), hostTime: HostClock.now))
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        }

        func stop() async {
            task?.cancel()
            isOn = false
        }
    }

    @Test func 저장하지_못하면_마이크를_끄고_다시_넣으면_이어진다() async throws {
        let folder = try TemporaryFolder(), chunks = folder.url.appending(path: "chunks")
        let session = RecordingSession(chunkDirectory: chunks, glossary: Glossary(), chunkSeconds: 0.3) { _ in }
        let source = Endless()
        try await session.add(source)
        try await Task.sleep(for: .milliseconds(200))
        #expect(await session.hasSource)
        // 폴더를 치우면 다음 조각을 열 때 실패한다
        try FileManager.default.removeItem(at: chunks)
        try await Task.sleep(for: .milliseconds(700))
        #expect(await session.hasSource == false)
        #expect(await source.isOn == false)
        try await session.add(source)
        try await Task.sleep(for: .milliseconds(200))
        #expect(await session.hasSource)
        await session.stop()
        #expect(!AudioChunk.list(in: chunks).isEmpty)
        #expect(await source.isOn == false)
    }

    @Test func 끝낸_회의에는_이어_할_일이_남지_않는다() async throws {
        let folder = try TemporaryFolder(), store = MeetingStore(root: folder.url)
        var meeting = Meeting(title: "회의", wantsSummary: false, staysLocal: true)
        meeting.unfinished = .redo
        let place = try store.create(meeting)
        #expect(store.loadAll().first?.0.unfinished == .redo)
        let done = await MeetingProcessor(store: store, separator: nil).process(meeting, in: place, provider: nil, redo: true)
        #expect(done.unfinished == nil && store.loadAll().first?.0.unfinished == nil)
    }
}
