import Foundation
import Testing
@testable import NotetakerKit

/// 녹음을 멈춘 뒤에 마이크가 켜져 있으면 안 된다. 권한 창이 떠 있는 동안 녹음을 마쳤더니
/// 허용한 순간 숨은 녹음이 시작된 일이 있었다.
struct StopRaceTests {
    let folder: TemporaryFolder
    let chunks: URL

    init() throws {
        folder = try TemporaryFolder()
        chunks = folder.url.appending(path: "chunks")
    }

    /// 허락을 받을 때까지 start가 끝나지 않는 입력. 켜져 있는 동안 20ms마다 소리를 보낸다.
    /// 진짜 마이크처럼 제 스레드에서 보낸다. Task로 보내면 함께 도는 시험이 스레드를 다 쓸 때 소리가 들어가지 않는다.
    private actor GatedSource: AudioSource {
        nonisolated let track = Track.mic
        private(set) var isRunning = false
        private(set) var starts = 0
        private var isAllowed: Bool
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private var pump: (any DispatchSourceTimer)?

        init(isAllowed: Bool) { self.isAllowed = isAllowed }

        func start(_ sink: @escaping @Sendable (VoiceBuffer) -> Void) async throws {
            starts += 1
            if !isAllowed { await withCheckedContinuation { waiting.append($0) } }
            isRunning = true
            pump?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "가짜 마이크", qos: .userInteractive))
            timer.schedule(deadline: .now(), repeating: .milliseconds(20))
            timer.setEventHandler { sink(VoiceBuffer(samples: [Int16](repeating: 900, count: 320), hostTime: HostClock.now)) }
            timer.resume()
            pump = timer
        }

        func stop() {
            isRunning = false
            pump?.cancel()
        }

        func hold() { isAllowed = false }

        func allow() {
            isAllowed = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    private func session() -> RecordingSession { RecordingSession(chunkDirectory: chunks, glossary: Glossary()) { _ in } }

    private func waitForStart(_ source: GatedSource, count: Int = 1) async throws {
        for _ in 0..<200 where await source.starts < count { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await source.starts == count)
    }

    @Test(.timeLimit(.minutes(1))) func 권한을_기다리는_동안_멈추면_허용해도_켜지지_않는다() async throws {
        let source = GatedSource(isAllowed: false), session = session()
        let adding = Task { try await session.add(source) }
        try await waitForStart(source)
        await session.stop()
        // 앱은 소리가 없는 회의 폴더를 휴지통으로 보낸다
        try? FileManager.default.removeItem(at: chunks)
        await source.allow()
        _ = await adding.result
        try await Task.sleep(for: .milliseconds(200))
        #expect(await !source.isRunning)
        #expect(!FileManager.default.fileExists(atPath: chunks.path))
    }

    @Test(.timeLimit(.minutes(1))) func 멈추면_마이크가_꺼지고_이어_하면_빈틈없이_이어진다() async throws {
        let begin = HostClock.now, source = GatedSource(isAllowed: true), session = session()
        try await session.add(source)
        try await Task.sleep(for: .milliseconds(400))
        await session.pause()
        #expect(await !source.isRunning)
        let paused = await session.elapsed
        try await Task.sleep(for: .milliseconds(1500))
        #expect(await session.elapsed == paused)
        await session.resume()
        #expect(await source.isRunning)
        try await Task.sleep(for: .milliseconds(400))
        await session.stop()
        #expect(await !source.isRunning)
        let chunks = AudioChunk.list(in: chunks)
        let end = chunks.map { $0.offset + $0.duration }.max() ?? 0
        // 멈춘 1.5초는 녹음에도 시각에도 들어가지 않는다. 맥이 바쁘면 기다린 시간이 늘어나므로 실제로 흐른 시간과 견준다
        let passed = HostClock.now - begin
        #expect(end > 0.5 && end < passed - 1.4, "\(end), \(passed)")
    }

    @Test(.timeLimit(.minutes(1))) func 멈춘_채_끝내도_앞의_녹음이_남고_다시_켜지지_않는다() async throws {
        let source = GatedSource(isAllowed: true), session = session()
        try await session.add(source)
        try await Task.sleep(for: .milliseconds(1000))
        await session.pause()
        await session.stop()
        await session.resume()
        await session.restartSources()
        #expect(await !source.isRunning)
        #expect(AudioChunk.list(in: chunks).map(\.duration).reduce(0, +) > 0.2)
    }

    @Test(.timeLimit(.minutes(1))) func 멈춘_동안_맥이_깨어도_마이크를_켜지_않는다() async throws {
        let source = GatedSource(isAllowed: true), session = session()
        try await session.add(source)
        await session.pause()
        await session.restartSources()
        #expect(await !source.isRunning)
        #expect(await source.starts == 1)
        await session.stop()
    }

    @Test(.timeLimit(.minutes(1))) func 권한을_기다리는_동안_멈추면_허용해도_이어_할_때까지_꺼져_있다() async throws {
        let source = GatedSource(isAllowed: false), session = session()
        let adding = Task { try await session.add(source) }
        try await waitForStart(source)
        await session.pause()
        await source.allow()
        _ = await adding.result
        #expect(await !source.isRunning)
        await session.resume()
        #expect(await source.isRunning)
        await session.stop()
        #expect(await !source.isRunning)
    }

    @Test func 멈춘_동안은_시각이_흐르지_않는다() {
        let clock = RecordingClock(begin: 100)
        clock.pause(at: 110)
        clock.pause(at: 112)
        #expect(clock.isPaused && clock.elapsed(at: 130) == 10)
        clock.resume(at: 130)
        #expect(clock.elapsed(at: 135) == 15 && clock.position(of: 135) == 15)
        #expect(clock.position(of: 105) == 5 && clock.position(of: 120) == nil)
    }

    @Test(.timeLimit(.minutes(1))) func 멈춘_세션에는_소스를_켤_수_없다() async throws {
        let source = GatedSource(isAllowed: true), session = session()
        await session.stop()
        await #expect(throws: (any Error).self) { try await session.add(source) }
        #expect(await !source.isRunning)
        #expect(!FileManager.default.fileExists(atPath: chunks.path))
        await source.stop()
    }

    @Test(.timeLimit(.minutes(1))) func 잠에서_깨어_다시_켜는_동안_멈추면_꺼진_채로_남는다() async throws {
        let source = GatedSource(isAllowed: true), session = session()
        try await session.add(source)
        await source.hold()
        let restarting = Task { await session.restartSources() }
        try await waitForStart(source, count: 2)
        await session.stop()
        let seconds = AudioChunk.list(in: chunks).map(\.duration).reduce(0, +)
        await source.allow()
        await restarting.value
        try await Task.sleep(for: .milliseconds(200))
        #expect(await !source.isRunning)
        #expect(AudioChunk.list(in: chunks).map(\.duration).reduce(0, +) == seconds)
    }
}
